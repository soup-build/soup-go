Name: 'samples-go-hello-shared-std'
Language: 'Go|0'
Version: 1.0.0
Dependencies: {
	# Use the standard library archives built by the go-std recipe instead of compiling them here
	Runtime: [
		'../std/'
	]
}
