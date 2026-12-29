#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../.." && pwd)}"
export PATH="$REPO_ROOT/third-party/oss-cad-suite/bin:$PATH"
ROOT="$REPO_ROOT"
VSRC="$ROOT/npc/vsrc"
B3="$SCRIPT_DIR"
PDK="${ICS55_PDK_STDCELL:-$ROOT/third-party/icsprout55-pdk/IP/STD_cell/ics55_LLSC_H7C_V1p10C100}"
FAIL_CNT=0
LIB_R="$PDK/ics55_LLSC_H7CR/liberty/ics55_LLSC_H7CR_typ_tt_1p2_25_nldm.lib"
LIB_L="$PDK/ics55_LLSC_H7CL/liberty/ics55_LLSC_H7CL_typ_tt_1p2_25_nldm.lib"
OUT_DIR="${1:-$B3/reports/lec}"
WORK_DIR="/tmp/ecc_b3_pipe/lec_work"
mkdir -p "$OUT_DIR" "$WORK_DIR"

DONT_USE="-dont_use *AO222* -dont_use *2BB2* -dont_use *AOI222* -dont_use *AOI33* -dont_use *OA222* -dont_use *OAI222* -dont_use *OAI33* -dont_use *NOR4*"

run_submod_lec() {
  local name="$1"
  local files="$2"
  local chparam_cmd="$3"
  local induct_seq="${4:-8}"
  local gold_v="$WORK_DIR/${name}_gold.v"
  local gate_v="$WORK_DIR/${name}_gate.v"
  local rpt="$OUT_DIR/lec_${name}.rpt"
  local log="$WORK_DIR/lec_${name}.log"

  echo "=== [LEC] Module: $name (seq=$induct_seq) ==="
  # Step 1: Synthesize submodule to ICSprout55 stdcells (no FSM re-encoding, matching ECC yosys_synthesis.tcl)
  yosys -q -l "$WORK_DIR/syn_${name}.log" -p "
    read_verilog -sv $files
    $chparam_cmd
    hierarchy -check -top $name
    proc; opt; memory; opt
    write_verilog -noattr -noexpr $gold_v
    techmap; opt
    dfflibmap -liberty $LIB_R -liberty $LIB_L
    abc -liberty $LIB_R -liberty $LIB_L $DONT_USE
    setundef -zero
    opt_clean -purge
    write_verilog -noattr -noexpr -nohex -nodec $gate_v
  "

  # Step 2: Formal LEC (RTL gold vs ICS55 gate netlist, matching ECC run_lec.tcl normalization)
  set +e
  yosys -q -l "$log" -p "
    # Gold (RTL elaborated)
    read_liberty -ignore_miss_func -ignore_miss_data_latch $LIB_R
    read_liberty -ignore_miss_func -ignore_miss_data_latch $LIB_L
    read_verilog -sv $files
    $chparam_cmd
    hierarchy -check -top $name
    proc; memory; async2sync; flatten
    splitnets -ports -format _
    opt_clean -purge
    design -stash gold
    design -reset

    # Gate (ICSprout55 mapped netlist)
    read_liberty -ignore_miss_func -ignore_miss_data_latch $LIB_R
    read_liberty -ignore_miss_func -ignore_miss_data_latch $LIB_L
    read_verilog -sv $gate_v
    hierarchy -top $name
    proc; memory; async2sync; flatten
    splitnets -ports -format _
    opt_clean -purge
    design -stash gate
    design -reset

    design -copy-from gold -as gold $name
    design -copy-from gate -as gate $name
    equiv_make gold gate equiv
    hierarchy -top equiv
    opt_clean -purge
    equiv_struct -icells
    equiv_simple -undef
    equiv_induct -undef -seq $induct_seq
    tee -o $rpt equiv_status
    equiv_status -assert
  "
  local rc=$?
  set -e
  if [ "$rc" -ne 0 ]; then
    FAIL_CNT=$((FAIL_CNT + 1))
  fi
  echo "--- Summary ($name, rc=$rc) ---"
  grep -E "Equivalence|Found a total|Unproven" "$rpt" | tail -n 10 || tail -n 10 "$rpt"
}

run_top_lec() {
  local gate_v="$1"
  local tag="$2"
  local induct_seq="${3:-4}"
  local rpt="$OUT_DIR/lec_${tag}.rpt"
  local log="$WORK_DIR/lec_${tag}.log"

  echo "=== [LEC] Top: rv32e_pipe_asic_top ($tag, seq=$induct_seq) ==="
  if [ ! -f "$gate_v" ]; then
    echo "SKIP: $gate_v not found"
    FAIL_CNT=$((FAIL_CNT + 1))
    return 0
  fi

  local gate_src="$gate_v"
  if [[ "$gate_v" == *.gz ]]; then
    gate_src="$WORK_DIR/${tag}_gate.v"
    gunzip -c "$gate_v" > "$gate_src"
  fi

  set +e
  yosys -q -l "$log" -p "
    # Gold (RTL)
    read_liberty -ignore_miss_func -ignore_miss_data_latch $LIB_R
    read_liberty -ignore_miss_func -ignore_miss_data_latch $LIB_L
    read_verilog -sv $VSRC/rv32e_muldiv.v $VSRC/rv32e_icache.v $VSRC/rv32e_dcache.v $VSRC/rv32e_pipe_core.v $VSRC/rv32e_pipe_top.v $B3/rv32e_pipe_asic_top.v
    hierarchy -check -top rv32e_pipe_asic_top
    proc; memory; async2sync; flatten
    splitnets -ports -format _
    opt_clean -purge
    design -stash gold
    design -reset

    # Gate (ECC synthesized / post-DRC netlist)
    read_liberty -ignore_miss_func -ignore_miss_data_latch $LIB_R
    read_liberty -ignore_miss_func -ignore_miss_data_latch $LIB_L
    read_verilog -sv $gate_src
    hierarchy -top rv32e_pipe_asic_top
    proc; memory; async2sync; flatten
    splitnets -ports -format _
    opt_clean -purge
    design -stash gate
    design -reset

    design -copy-from gold -as gold rv32e_pipe_asic_top
    design -copy-from gate -as gate rv32e_pipe_asic_top
    equiv_make gold gate equiv
    hierarchy -top equiv
    opt_clean -purge
    equiv_struct -icells
    equiv_simple -undef
    equiv_induct -undef -seq $induct_seq
    tee -o $rpt equiv_status
    equiv_status -assert
  "
  local rc=$?
  set -e
  if [ "$rc" -ne 0 ]; then
    FAIL_CNT=$((FAIL_CNT + 1))
  fi
  echo "--- Summary ($tag, rc=$rc) ---"
  grep -E "Equivalence|Found a total|Unproven" "$rpt" | tail -n 10 || tail -n 10 "$rpt"
}

TARGET="${2:-all}"

case "$TARGET" in
  submods)
    run_submod_lec rv32e_muldiv "$VSRC/rv32e_muldiv.v" "" 8
    run_submod_lec rv32e_icache "$VSRC/rv32e_icache.v" "chparam -set NUM_SETS 16 -set NUM_WAYS 1 -set SYNC_READ 1 -set CACHE_FLASH_EN 1 rv32e_icache" 8
    run_submod_lec rv32e_dcache "$VSRC/rv32e_dcache.v" "chparam -set NUM_SETS 16 -set NUM_WAYS 1 -set SYNC_READ 1 rv32e_dcache" 8
    ;;
  core)
    run_submod_lec rv32e_pipe_core "$VSRC/rv32e_muldiv.v $VSRC/rv32e_pipe_core.v" "chparam -set RESET_PC 32'h80000000 -set BP_ENTRIES 16 rv32e_pipe_core" 4
    ;;
  top)
    TOP_NETLIST="${3:-$B3/signoff/rv32e_pipe_Synthesis.v.gz}"
    run_top_lec "$TOP_NETLIST" "rv32e_pipe_asic_top_syn" 4
    ;;
  all)
    run_submod_lec rv32e_muldiv "$VSRC/rv32e_muldiv.v" "" 8
    run_submod_lec rv32e_icache "$VSRC/rv32e_icache.v" "chparam -set NUM_SETS 16 -set NUM_WAYS 1 -set SYNC_READ 1 -set CACHE_FLASH_EN 1 rv32e_icache" 8
    run_submod_lec rv32e_dcache "$VSRC/rv32e_dcache.v" "chparam -set NUM_SETS 16 -set NUM_WAYS 1 -set SYNC_READ 1 rv32e_dcache" 8
    run_submod_lec rv32e_pipe_core "$VSRC/rv32e_muldiv.v $VSRC/rv32e_pipe_core.v" "chparam -set RESET_PC 32'h80000000 -set BP_ENTRIES 16 rv32e_pipe_core" 4
    TOP_NETLIST="${3:-$B3/signoff/rv32e_pipe_Synthesis.v.gz}"
    run_top_lec "$TOP_NETLIST" "rv32e_pipe_asic_top_syn" 4
    ;;
  *)
    echo "Usage: $0 [out_dir] [submods|core|top|all] [top_netlist.v]"
    exit 2
    ;;
esac
exit "$FAIL_CNT"
