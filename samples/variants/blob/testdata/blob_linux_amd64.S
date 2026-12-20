// Source of ../blob_linux_amd64.syso:
//   as -o ../blob_linux_amd64.syso blob_linux_amd64.S
	.data
	.globl soup_go_blob_value
	.type soup_go_blob_value, @object
	.size soup_go_blob_value, 8
soup_go_blob_value:
	.quad 20261220
	.section .note.GNU-stack,"",@progbits
