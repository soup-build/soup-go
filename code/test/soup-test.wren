// The "soup-test" module: an in-memory stand-in for the Soup generate host.
// Mirrors the module Soup's own generate-test tool provides, plus preprocessor operations.

class SoupTestOperation {
	construct new(title, executable, arguments, workingDirectory, declaredInput, declaredOutput) {
		_title = title
		_executable = executable
		_arguments = arguments
		_workingDirectory = workingDirectory
		_declaredInput = declaredInput
		_declaredOutput = declaredOutput
	}

	title { _title }
	executable { _executable }
	arguments { _arguments }
	workingDirectory { _workingDirectory }
	declaredInput { _declaredInput }
	declaredOutput { _declaredOutput }

	==(other) {
		return this.toString == other.toString
	}

	toString {
		return "SoupTestOperation { Title=%(_title), Executable=%(_executable), Arguments=%(_arguments), WorkingDirectory=%(_workingDirectory), DeclaredInput=%(_declaredInput), DeclaredOutput=%(_declaredOutput) }"
	}
}

class SoupTest {
	static initialize() {
		__globalState = {}
		__activeState = {}
		__sharedState = {}
		__operations = []
		__preprocessorOperations = []
		__logs = []
	}

	static operations { __operations }
	static preprocessorOperations { __preprocessorOperations }
	static logs { __logs }

	static globalState {
		if (__globalState is Null) Fiber.abort("Must initialize global state before access.")
		return __globalState
	}

	static activeState {
		if (__activeState is Null) Fiber.abort("Must initialize active state before access.")
		return __activeState
	}

	static sharedState {
		if (__sharedState is Null) Fiber.abort("Must initialize shared state before access.")
		return __sharedState
	}

	static createOperation(title, executable, arguments, workingDirectory, declaredInput, declaredOutput) {
		if (__operations is Null) Fiber.abort("Operations not initialized.")
		__operations.add(SoupTestOperation.new(title, executable, arguments, workingDirectory, declaredInput, declaredOutput))
	}

	static createPreprocessorOperation(title, executable, arguments, workingDirectory, declaredInput) {
		if (__preprocessorOperations is Null) Fiber.abort("Operations not initialized.")
		__preprocessorOperations.add(SoupTestOperation.new(title, executable, arguments, workingDirectory, declaredInput, []))
	}

	static info(message) {
		if (__logs is Null) Fiber.abort("Logs not initialized.")
		__logs.add("INFO: %(message)")
	}

	static warning(message) {
		if (__logs is Null) Fiber.abort("Logs not initialized.")
		__logs.add("WARNING: %(message)")
	}

	static error(message) {
		if (__logs is Null) Fiber.abort("Logs not initialized.")
		__logs.add("ERROR: %(message)")
	}
}
