Version: 6
Closure: {
	Go: {
		'samples-go-hello-shared-std': { Version: './', Build: '0', Tool: '0' }
		'go-std': { Version: '../std/', Build: '0', Tool: '0' }
	}
}
Builds: {
	'0': {
		Wren: {
			'soup|go': { Version: '../../code/extension/' }
		}
	}
}
Tools: {
	'0': {

	}
}
