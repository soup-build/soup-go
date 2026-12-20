import "./extension-tests/planner/go-naming-unit-tests" for GoNamingUnitTests
import "./extension-tests/planner/go-import-config-unit-tests" for GoImportConfigUnitTests
import "./extension-tests/planner/go-embed-unit-tests" for GoEmbedUnitTests
import "./extension-tests/planner/go-loader-unit-tests" for GoLoaderUnitTests
import "./extension-tests/planner/go-planner-unit-tests" for GoPlannerUnitTests
import "./extension-tests/tasks/build-task-unit-tests" for BuildTaskUnitTests
import "./extension-tests/tasks/initialize-defaults-task-unit-tests" for InitializeDefaultsTaskUnitTests
import "./extension-tests/tasks/recipe-build-task-unit-tests" for RecipeBuildTaskUnitTests
import "./extension-tests/tasks/resolve-tools-task-unit-tests" for ResolveToolsTaskUnitTests

var uut

// Planner.UnitTests
uut = GoNamingUnitTests.new()
uut.RunTests()
uut = GoImportConfigUnitTests.new()
uut.RunTests()
uut = GoEmbedUnitTests.new()
uut.RunTests()
uut = GoLoaderUnitTests.new()
uut.RunTests()
uut = GoPlannerUnitTests.new()
uut.RunTests()

// Extension.UnitTests
uut = InitializeDefaultsTaskUnitTests.new()
uut.RunTests()
uut = ResolveToolsTaskUnitTests.new()
uut.RunTests()
uut = RecipeBuildTaskUnitTests.new()
uut.RunTests()
uut = BuildTaskUnitTests.new()
uut.RunTests()

System.print("All tests passed")
