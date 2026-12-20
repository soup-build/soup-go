// Assertions for the unit tests.

import "soup|build-utils:./list-extensions" for ListExtensions
import "soup|build-utils:./map-extensions" for MapExtensions

class Assert {
	static True(value) {
		if (!value) Fiber.abort("Value must be true")
	}

	static False(value) {
		if (value) Fiber.abort("Value must be false")
	}

	static Equal(expected, actual) {
		if (!(expected == actual)) {
			System.print("Expected: %(expected)")
			System.print("Actual  : %(actual)")
			Fiber.abort("Values must be equal")
		}
	}

	static ListEqual(expected, actual) {
		if (!ListExtensions.SequenceEqual(expected, actual)) {
			System.print("Expected: %(expected)")
			System.print("Actual  : %(actual)")
			if (expected is List && actual is List) {
				var count = expected.count.min(actual.count)
				for (i in 0...count) {
					if (!(expected[i] == actual[i])) {
						System.print("First difference at index %(i):")
						System.print("  expected: %(expected[i])")
						System.print("  actual  : %(actual[i])")
						break
					}
				}
				if (expected.count != actual.count) {
					System.print("Counts differ: expected %(expected.count), actual %(actual.count)")
				}
			}
			Fiber.abort("Values must be equal")
		}
	}

	static MapEqual(expected, actual) {
		if (!MapExtensions.Equal(expected, actual)) {
			System.print("Expected: %(expected)")
			System.print("Actual  : %(actual)")
			Fiber.abort("Values must be equal")
		}
	}

	// Verify the function aborts with a message containing the expected text.
	static Aborts(expectedText, fn) {
		var fiber = Fiber.new(fn)
		fiber.try()
		if (fiber.error == null) {
			Fiber.abort("Expected an abort containing \"%(expectedText)\" but the call succeeded")
		}
		if (!fiber.error.contains(expectedText)) {
			System.print("Expected abort containing: %(expectedText)")
			System.print("Actual abort             : %(fiber.error)")
			Fiber.abort("Abort message mismatch")
		}
	}
}
