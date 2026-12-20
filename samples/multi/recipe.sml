Name: 'samples-go-multi'
Language: 'Go|0'
Version: 1.0.0
# Several main packages: name the one `soup run` starts
Run: 'example.com/multi/cmd/a'
Tests: {
	Build: true
	Run: true
}
