// <copyright file="go-operation.wren" company="Soup">
// Copyright (c) Soup. All rights reserved.
// </copyright>

/// <summary>
/// One planned build operation. Plain strings only, so the planner stays free of the Soup API.
/// An executable of "./writefile.exe" is the Soup in-process write: arguments are [file, content].
/// </summary>
class GoOperation {
	construct new(title, executable, arguments, workingDirectory, declaredInput, declaredOutput) {
		_title = title
		_executable = executable
		_arguments = arguments
		_workingDirectory = workingDirectory
		_declaredInput = declaredInput
		_declaredOutput = declaredOutput
	}

	static WriteFileExecutable { "./writefile.exe" }

	static WriteFile(workingDirectory, file, content) {
		return GoOperation.new(
			"WriteFile [%(file)]",
			GoOperation.WriteFileExecutable,
			[file, content],
			workingDirectory,
			[],
			[file])
	}

	Title { _title }
	Executable { _executable }
	Arguments { _arguments }
	WorkingDirectory { _workingDirectory }
	DeclaredInput { _declaredInput }
	DeclaredOutput { _declaredOutput }

	IsWriteFile { _executable == GoOperation.WriteFileExecutable }

	/// <summary>
	/// The command as one line, for comparing against `go build -n`.
	/// </summary>
	CommandLine { ([_executable] + _arguments).join(" ") }

	toString {
		return "GoOperation { Title=%(_title), WorkingDirectory=%(_workingDirectory), Executable=%(_executable), Arguments=%(_arguments), DeclaredInput=%(_declaredInput), DeclaredOutput=%(_declaredOutput) }"
	}
}
