#include "textflag.h"

// func Sum(xs []uint64) uint64
TEXT ·Sum(SB), NOSPLIT, $0-32
	MOVQ xs_base+0(FP), SI
	MOVQ xs_len+8(FP), CX
	XORQ AX, AX
	TESTQ CX, CX
	JZ   done
loop:
	ADDQ (SI), AX
	ADDQ $8, SI
	DECQ CX
	JNZ  loop
done:
	MOVQ AX, ret+24(FP)
	RET
