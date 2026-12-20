Name: 'go'
Language: 'Wren|0'
Version: 0.1.0
Source: [
	'tasks/build-task.wren'
	'tasks/initialize-defaults-task.wren'
	'tasks/recipe-build-task.wren'
	'tasks/resolve-tools-task.wren'
	'planner/go-embed.wren'
	'planner/go-import-config.wren'
	'planner/go-loader.wren'
	'planner/go-naming.wren'
	'planner/go-operation.wren'
	'planner/go-planner.wren'
]
Dependencies: {
	Runtime: [
		'soup|build-utils@0'
	]
}
