#include "textflag.h"

// func Value() uint64
TEXT ·Value(SB), NOSPLIT, $0-8
	MOVQ soup_go_blob_value(SB), AX
	MOVQ AX, ret+0(FP)
	RET
