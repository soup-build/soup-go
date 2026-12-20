import "soup" for Soup, SoupTask
import "soup|build-utils:./path" for Path

class SpikeTask is SoupTask {
	static runBefore { [] }
	static runAfter { [] }
	static evaluate() {
		var globalState = Soup.globalState
		var context = globalState["Context"]
		var packageDir = context["PackageDirectory"]
		var targetDir = context["TargetDirectory"]
		Soup.info("pkg=%(packageDir) target=%(targetDir)")
		if (!globalState.containsKey("Preprocessors")) {
			Soup.createPreprocessorOperation(
				"go list",
				"/usr/bin/env",
				["GOENV=off", "GOCACHE=%(targetDir)gocache", "GOMODCACHE=/home/vscode/go/pkg/mod", "GOFLAGS=-mod=readonly", "GOPROXY=off", "GOTOOLCHAIN=local", "CGO_ENABLED=0", "GOWORK=off",
				 "/home/vscode/sdk/go1.27.5/bin/go", "list", "-deps", "-test", "-f", "'{{.ImportPath}}': { Dir: '{{.Dir}}', Name: '{{.Name}}', GoFiles: [{{range .GoFiles}}'{{.}}',{{end}}], Imports: [{{range .Imports}}'{{.}}',{{end}}], ImportMap: { {{range $k, $v := .ImportMap}}'{{$k}}': '{{$v}}',{{end}} } }", "./..."],
				packageDir,
				[])
		} else {
			var result = globalState["Preprocessors"][0]["Result"]
			Soup.info("packages: %(result.count)")
			Soup.info("main: %(result["example.com/hello"])")
		}
	}
}
