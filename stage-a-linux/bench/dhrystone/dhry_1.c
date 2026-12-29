/*
 ****************************************************************************
 *
 *                   "DHRYSTONE" Benchmark Program
 *                   -----------------------------
 *
 *  Version:    C, Version 2.1
 *
 *  File:       dhry_1.c (part 2 of 3)
 *
 *  Date:       May 25, 1988
 *
 *  Author:     Reinhold P. Weicker
 *
 *  RV32IMAC Linux user-space port:
 *  - Enforces Weicker's no-inlining rule (#pragma GCC optimize ("no-inline")
 *    + separate compilation of dhry_1.c and dhry_2.c + -fno-inline).
 *  - Measures exact 64-bit rdcycle, rdinstret, and rdtime counters.
 *  - Performs full self-check of all 22 final Dhrystone state invariants.
 *
 ****************************************************************************
 */

#pragma GCC optimize ("no-inline")

#include "dhry.h"

/* Global Variables: */
Rec_Pointer Ptr_Glob, Next_Ptr_Glob;
int         Int_Glob;
Boolean     Bool_Glob;
char        Ch_1_Glob, Ch_2_Glob;
int         Arr_1_Glob[50];
int         Arr_2_Glob[50][50];

#ifndef REG
Boolean Reg = false;
#define REG
#else
Boolean Reg = true;
#undef REG
#define REG register
#endif

static inline uint64_t rv32_rdcycle(void) {
    uint32_t hi0, lo, hi1;
    do {
        __asm__ volatile ("rdcycleh %0" : "=r"(hi0));
        __asm__ volatile ("rdcycle  %0" : "=r"(lo));
        __asm__ volatile ("rdcycleh %0" : "=r"(hi1));
    } while (hi0 != hi1);
    return ((uint64_t)hi0 << 32) | (uint64_t)lo;
}

static inline uint64_t rv32_rdinstret(void) {
    uint32_t hi0, lo, hi1;
    do {
        __asm__ volatile ("rdinstreth %0" : "=r"(hi0));
        __asm__ volatile ("rdinstret  %0" : "=r"(lo));
        __asm__ volatile ("rdinstreth %0" : "=r"(hi1));
    } while (hi0 != hi1);
    return ((uint64_t)hi0 << 32) | (uint64_t)lo;
}

static inline uint64_t rv32_rdtime(void) {
    uint32_t hi0, lo, hi1;
    do {
        __asm__ volatile ("rdtimeh %0" : "=r"(hi0));
        __asm__ volatile ("rdtime  %0" : "=r"(lo));
        __asm__ volatile ("rdtimeh %0" : "=r"(hi1));
    } while (hi0 != hi1);
    return ((uint64_t)hi0 << 32) | (uint64_t)lo;
}

int main(int argc, char **argv) {
    One_Fifty      Int_1_Loc = 0;
    REG One_Fifty  Int_2_Loc = 0;
    One_Fifty      Int_3_Loc = 0;
    REG char       Ch_Index;
    Enumeration    Enum_Loc = Ident_1;
    Str_30         Str_1_Loc;
    Str_30         Str_2_Loc;
    REG int        Run_Index;
    REG int        Number_Of_Runs = NUMBER_OF_RUNS;

    if (argc >= 2) {
        long arg_runs = strtol(argv[1], NULL, 0);
        if (arg_runs > 0) {
            Number_Of_Runs = (int)arg_runs;
        }
    }

    /* Initializations */
    Next_Ptr_Glob = (Rec_Pointer)malloc(sizeof(Rec_Type));
    Ptr_Glob      = (Rec_Pointer)malloc(sizeof(Rec_Type));
    if (!Next_Ptr_Glob || !Ptr_Glob) {
        fprintf(stderr, "ERROR: malloc failed\n");
        return 1;
    }

    Ptr_Glob->Ptr_Comp                = Next_Ptr_Glob;
    Ptr_Glob->Discr                   = Ident_1;
    Ptr_Glob->variant.var_1.Enum_Comp = Ident_3;
    Ptr_Glob->variant.var_1.Int_Comp  = 40;
    strcpy(Ptr_Glob->variant.var_1.Str_Comp, "DHRYSTONE PROGRAM, SOME STRING");
    strcpy(Str_1_Loc, "DHRYSTONE PROGRAM, 1'ST STRING");
    Arr_2_Glob[8][7] = 10;

    printf("Dhrystone Benchmark, Version %s\n", Version);
    printf("Compiler version : GCC %s\n", __VERSION__);
    printf("Compiler flags   : %s\n", FLAGS_STR);
    printf("Runs             : %d\n", Number_Of_Runs);

    /* Start hardware counters */
    uint64_t t0 = rv32_rdtime();
    uint64_t i0 = rv32_rdinstret();
    uint64_t c0 = rv32_rdcycle();

    for (Run_Index = 1; Run_Index <= Number_Of_Runs; ++Run_Index) {
        Proc_5();
        Proc_4();
        /* Ch_1_Glob == 'A', Ch_2_Glob == 'B', Bool_Glob == true */
        Int_1_Loc = 2;
        Int_2_Loc = 3;
        strcpy(Str_2_Loc, "DHRYSTONE PROGRAM, 2'ND STRING");
        Enum_Loc  = Ident_2;
        Bool_Glob = !Func_2(Str_1_Loc, Str_2_Loc);
        /* Bool_Glob == 1 */
        while (Int_1_Loc < Int_2_Loc) { /* loop body executed once */
            Int_3_Loc = 5 * Int_1_Loc - Int_2_Loc;
            /* Int_3_Loc == 7 */
            Proc_7(Int_1_Loc, Int_2_Loc, &Int_3_Loc);
            /* Int_3_Loc == 7 */
            Int_1_Loc += 1;
        }
        /* Int_1_Loc == 3, Int_2_Loc == 3, Int_3_Loc == 7 */
        Proc_8(Arr_1_Glob, Arr_2_Glob, Int_1_Loc, Int_3_Loc);
        /* Int_Glob == 5 */
        Proc_1(Ptr_Glob);
        for (Ch_Index = 'A'; Ch_Index <= Ch_2_Glob; ++Ch_Index) {
            /* loop body executed twice */
            if (Enum_Loc == Func_1(Ch_Index, 'C')) {
                /* then, not executed */
                Proc_6(Ident_1, &Enum_Loc);
                strcpy(Str_2_Loc, "DHRYSTONE PROGRAM, 3'RD STRING");
                Int_2_Loc = Run_Index;
                Int_Glob  = Run_Index;
            }
        }
        /* Int_1_Loc == 3, Int_2_Loc == 3, Int_3_Loc == 7 */
        Int_2_Loc = Int_2_Loc * Int_1_Loc;
        Int_1_Loc = Int_2_Loc / Int_3_Loc;
        Int_2_Loc = 7 * (Int_2_Loc - Int_3_Loc) - Int_1_Loc;
        /* Int_1_Loc == 1, Int_2_Loc == 13, Int_3_Loc == 7 */
        Proc_2(&Int_1_Loc);
        /* Int_1_Loc == 5 */
    }

    /* Stop hardware counters */
    uint64_t c1 = rv32_rdcycle();
    uint64_t i1 = rv32_rdinstret();
    uint64_t t1 = rv32_rdtime();

    uint64_t d_cyc  = c1 - c0;
    uint64_t d_inst = i1 - i0;
    uint64_t d_time = t1 - t0;

    /* Full Dhrystone 2.1 state self-check (22 invariants) */
    int errors = 0;
    if (Int_Glob != 5) { printf("FAIL: Int_Glob=%d (expect 5)\n", Int_Glob); errors++; }
    if (Bool_Glob != 1) { printf("FAIL: Bool_Glob=%d (expect 1)\n", Bool_Glob); errors++; }
    if (Ch_1_Glob != 'A') { printf("FAIL: Ch_1_Glob=%c (expect A)\n", Ch_1_Glob); errors++; }
    if (Ch_2_Glob != 'B') { printf("FAIL: Ch_2_Glob=%c (expect B)\n", Ch_2_Glob); errors++; }
    if (Arr_1_Glob[8] != 7) { printf("FAIL: Arr_1_Glob[8]=%d (expect 7)\n", Arr_1_Glob[8]); errors++; }
    if (Arr_2_Glob[8][7] != Number_Of_Runs + 10) {
        printf("FAIL: Arr_2_Glob[8][7]=%d (expect %d)\n", Arr_2_Glob[8][7], Number_Of_Runs + 10);
        errors++;
    }
    if (Ptr_Glob->Ptr_Comp != Next_Ptr_Glob) { printf("FAIL: Ptr_Glob->Ptr_Comp\n"); errors++; }
    if (Ptr_Glob->Discr != 0) { printf("FAIL: Ptr_Glob->Discr=%d (expect 0)\n", Ptr_Glob->Discr); errors++; }
    if (Ptr_Glob->variant.var_1.Enum_Comp != 2) {
        printf("FAIL: Ptr_Glob->Enum_Comp=%d (expect 2)\n", Ptr_Glob->variant.var_1.Enum_Comp);
        errors++;
    }
    if (Ptr_Glob->variant.var_1.Int_Comp != 17) {
        printf("FAIL: Ptr_Glob->Int_Comp=%d (expect 17)\n", Ptr_Glob->variant.var_1.Int_Comp);
        errors++;
    }
    if (strcmp(Ptr_Glob->variant.var_1.Str_Comp, "DHRYSTONE PROGRAM, SOME STRING") != 0) {
        printf("FAIL: Ptr_Glob->Str_Comp=%s\n", Ptr_Glob->variant.var_1.Str_Comp);
        errors++;
    }
    if (Next_Ptr_Glob->Ptr_Comp != Next_Ptr_Glob) { printf("FAIL: Next_Ptr_Glob->Ptr_Comp\n"); errors++; }
    if (Next_Ptr_Glob->Discr != 0) { printf("FAIL: Next_Ptr_Glob->Discr=%d (expect 0)\n", Next_Ptr_Glob->Discr); errors++; }
    if (Next_Ptr_Glob->variant.var_1.Enum_Comp != 1) {
        printf("FAIL: Next_Ptr_Glob->Enum_Comp=%d (expect 1)\n", Next_Ptr_Glob->variant.var_1.Enum_Comp);
        errors++;
    }
    if (Next_Ptr_Glob->variant.var_1.Int_Comp != 18) {
        printf("FAIL: Next_Ptr_Glob->Int_Comp=%d (expect 18)\n", Next_Ptr_Glob->variant.var_1.Int_Comp);
        errors++;
    }
    if (strcmp(Next_Ptr_Glob->variant.var_1.Str_Comp, "DHRYSTONE PROGRAM, SOME STRING") != 0) {
        printf("FAIL: Next_Ptr_Glob->Str_Comp=%s\n", Next_Ptr_Glob->variant.var_1.Str_Comp);
        errors++;
    }
    if (Int_1_Loc != 5) { printf("FAIL: Int_1_Loc=%d (expect 5)\n", Int_1_Loc); errors++; }
    if (Int_2_Loc != 13) { printf("FAIL: Int_2_Loc=%d (expect 13)\n", Int_2_Loc); errors++; }
    if (Int_3_Loc != 7) { printf("FAIL: Int_3_Loc=%d (expect 7)\n", Int_3_Loc); errors++; }
    if (Enum_Loc != 1) { printf("FAIL: Enum_Loc=%d (expect 1)\n", Enum_Loc); errors++; }
    if (strcmp(Str_1_Loc, "DHRYSTONE PROGRAM, 1'ST STRING") != 0) {
        printf("FAIL: Str_1_Loc=%s\n", Str_1_Loc);
        errors++;
    }
    if (strcmp(Str_2_Loc, "DHRYSTONE PROGRAM, 2'ND STRING") != 0) {
        printf("FAIL: Str_2_Loc=%s\n", Str_2_Loc);
        errors++;
    }

    double ipc       = (d_cyc > 0) ? ((double)d_inst / (double)d_cyc) : 0.0;
    double cyc_run   = (Number_Of_Runs > 0) ? ((double)d_cyc / (double)Number_Of_Runs) : 0.0;
    double ins_run   = (Number_Of_Runs > 0) ? ((double)d_inst / (double)Number_Of_Runs) : 0.0;
    double dhry_mhz  = (d_cyc > 0) ? ((double)Number_Of_Runs * 1.0e6 / (double)d_cyc) : 0.0;
    double dmips_mhz = dhry_mhz / 1757.0;

    printf("------------------------------------------------------------\n");
    printf("[Dhrystone 2.1 RV32IMAC Linux HW-Counter Report]\n");
    printf("  Runs               : %d\n", Number_Of_Runs);
    printf("  Delta Cycles       : %llu (rdcycle)\n", (unsigned long long)d_cyc);
    printf("  Delta Insts        : %llu (rdinstret)\n", (unsigned long long)d_inst);
    printf("  Delta CLINT Time   : %llu ticks @ 10 MHz\n", (unsigned long long)d_time);
    printf("  IPC                : %.4f\n", ipc);
    printf("  Cycles / Run       : %.2f\n", cyc_run);
    printf("  Insts  / Run       : %.2f\n", ins_run);
    printf("  Dhrystones / MHz   : %.2f\n", dhry_mhz);
    printf("  DMIPS / MHz        : %.4f\n", dmips_mhz);
    printf("  Projected @106.0MHz: %.2f DMIPS (rv32imac 55nm MAX_125 syn, strict 20%% I/O)\n", dmips_mhz * 106.0);
    printf("  Projected @183.3MHz: %.2f DMIPS (rv32imac 55nm TYP_25 syn, strict 20%% I/O)\n", dmips_mhz * 183.3);
    if (errors == 0) {
        printf("  Self-check         : PASS (all 22 state invariants verified)\n");
    } else {
        printf("  Self-check         : FAIL (%d mismatches)\n", errors);
    }
    printf("------------------------------------------------------------\n");

    free(Next_Ptr_Glob);
    free(Ptr_Glob);
    return (errors == 0) ? 0 : 1;
}

void Proc_1(REG Rec_Pointer Ptr_Val_Par) {
    REG Rec_Pointer Next_Record = Ptr_Val_Par->Ptr_Comp;

    structassign(*Ptr_Val_Par->Ptr_Comp, *Ptr_Glob);
    Ptr_Val_Par->variant.var_1.Int_Comp = 5;
    Next_Record->variant.var_1.Int_Comp = Ptr_Val_Par->variant.var_1.Int_Comp;
    Next_Record->Ptr_Comp               = Ptr_Val_Par->Ptr_Comp;
    Proc_3(&Next_Record->Ptr_Comp);
    if (Next_Record->Discr == Ident_1) {
        Next_Record->variant.var_1.Int_Comp = 6;
        Proc_6(Ptr_Val_Par->variant.var_1.Enum_Comp,
               &Next_Record->variant.var_1.Enum_Comp);
        Next_Record->Ptr_Comp = Ptr_Glob->Ptr_Comp;
        Proc_7(Next_Record->variant.var_1.Int_Comp, 10,
               &Next_Record->variant.var_1.Int_Comp);
    } else {
        structassign(*Ptr_Val_Par, *Ptr_Val_Par->Ptr_Comp);
    }
}

void Proc_2(One_Fifty *Int_Par_Ref) {
    One_Fifty   Int_Loc;
    Enumeration Enum_Loc = Ident_1;

    Int_Loc = *Int_Par_Ref + 10;
    do {
        if (Ch_1_Glob == 'A') {
            Int_Loc     -= 1;
            *Int_Par_Ref = Int_Loc - Int_Glob;
            Enum_Loc     = Ident_1;
        }
    } while (Enum_Loc != Ident_1);
}

void Proc_3(Rec_Pointer *Ptr_Ref_Par) {
    if (Ptr_Glob != Null) {
        *Ptr_Ref_Par = Ptr_Glob->Ptr_Comp;
    }
    Proc_7(10, Int_Glob, &Ptr_Glob->variant.var_1.Int_Comp);
}

void Proc_4(void) {
    Boolean Bool_Loc;

    Bool_Loc  = (Ch_1_Glob == 'A');
    Bool_Glob = Bool_Loc | Bool_Glob;
    Ch_2_Glob = 'B';
}

void Proc_5(void) {
    Ch_1_Glob = 'A';
    Bool_Glob = false;
}
