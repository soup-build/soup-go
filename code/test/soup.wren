// The "soup" module as seen by tasks under test. Everything is forwarded to SoupTest.
import "soup-test" for SoupTest

class SoupTask {
	static runBefore { [] }
	static runAfter { [] }
	static evaluate() {}
}

class Soup {
	static globalState { SoupTest.globalState }
	static activeState { SoupTest.activeState }
	static sharedState { SoupTest.sharedState }

	static createOperation(title, executable, arguments, workingDirectory, declaredInput, declaredOutput) {
		if (!(title is String)) Fiber.abort("Title must be a string.")
		if (!(executable is String)) Fiber.abort("Executable must be a string.")
		if (!(arguments is List)) Fiber.abort("Arguments must be a list.")
		if (!(workingDirectory is String)) Fiber.abort("WorkingDirectory must be a string.")
		if (!(declaredInput is List)) Fiber.abort("DeclaredInput must be a list.")
		if (!(declaredOutput is List)) Fiber.abort("DeclaredOutput must be a list.")
		SoupTest.createOperation(title, executable, arguments, workingDirectory, declaredInput, declaredOutput)
	}

	static createPreprocessorOperation(title, executable, arguments, workingDirectory, declaredInput) {
		if (!(title is String)) Fiber.abort("Title must be a string.")
		if (!(executable is String)) Fiber.abort("Executable must be a string.")
		if (!(arguments is List)) Fiber.abort("Arguments must be a list.")
		if (!(workingDirectory is String)) Fiber.abort("WorkingDirectory must be a string.")
		if (!(declaredInput is List)) Fiber.abort("DeclaredInput must be a list.")
		SoupTest.createPreprocessorOperation(title, executable, arguments, workingDirectory, declaredInput)
	}

	static info(message) {
		if (!(message is String)) Fiber.abort("Message must be a string.")
		SoupTest.info(message)
	}

	static warning(message) {
		if (!(message is String)) Fiber.abort("Message must be a string.")
		SoupTest.warning(message)
	}

	static error(message) {
		if (!(message is String)) Fiber.abort("Message must be a string.")
		SoupTest.error(message)
	}
}
