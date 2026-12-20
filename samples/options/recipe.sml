Name: 'samples-go-options'
Language: 'Go|0'
Version: 1.0.0
# The binary of cmd/tool is written as bin/options-tool
Executables: {
	'example.com/options/cmd/tool': 'options-tool'
}
Tests: {
	Build: true
	Run: true
	# Built, not run: its test always fails
	SkipRun: [
		'example.com/options/skipped'
	]
	Arguments: [
		'-test.short'
	]
	Timeout: '90s'
	Environment: {
		'SOUP_GO_SAMPLE': 'from the recipe'
	}
}
