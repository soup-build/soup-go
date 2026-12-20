# The Go standard library, compiled once and shared with every recipe that lists this one
# under Dependencies.Runtime. There is no go.mod here: 'std' is not part of any module.
Name: 'go-std'
Language: 'Go|0'
Version: 1.0.0
Packages: [
	'std'
]
