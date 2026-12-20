// A minimal Wren host for running the soup-go unit tests without a built copy of Soup's
// generate-test tool. It resolves imports the same way the Soup Wren host does:
//   "soup" and "soup-test"      built-in modules, loaded from code/test/*.wren
//   "<bundle>:./relative/path"  a bundle root given with --bundle name=dir
//   "./relative/path"           relative to the importing file
//
// Usage: wren-test-host <script.wren> <builtin-dir> [--bundle name=dir]...

#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "wren.h"

#define MAX_BUNDLES 16

static const char *builtinDirectory = NULL;
static const char *bundleNames[MAX_BUNDLES];
static const char *bundleRoots[MAX_BUNDLES];
static int bundleCount = 0;

static char *duplicate(const char *value) {
	size_t size = strlen(value) + 1;
	char *result = (char *)malloc(size);
	memcpy(result, value, size);
	return result;
}

static int isBuiltin(const char *name) {
	return strcmp(name, "soup") == 0 || strcmp(name, "soup-test") == 0;
}

static char *readFile(const char *path) {
	FILE *file = fopen(path, "rb");
	if (file == NULL)
		return NULL;
	fseek(file, 0, SEEK_END);
	long size = ftell(file);
	fseek(file, 0, SEEK_SET);
	char *buffer = (char *)malloc((size_t)size + 1);
	size_t read = fread(buffer, 1, (size_t)size, file);
	buffer[read] = '\0';
	fclose(file);
	// Skip a UTF-8 byte order mark
	if (read >= 3 && (unsigned char)buffer[0] == 0xEF && (unsigned char)buffer[1] == 0xBB &&
		(unsigned char)buffer[2] == 0xBF) {
		memmove(buffer, buffer + 3, read - 3 + 1);
	}
	return buffer;
}

static const char *resolveModule(WrenVM *vm, const char *importer, const char *name) {
	(void)vm;
	char joined[PATH_MAX * 2];
	if (isBuiltin(name))
		return duplicate(name);

	const char *separator = strchr(name, ':');
	if (separator != NULL) {
		size_t bundleNameSize = (size_t)(separator - name);
		const char *root = NULL;
		for (int i = 0; i < bundleCount; i++) {
			if (strlen(bundleNames[i]) == bundleNameSize &&
				strncmp(bundleNames[i], name, bundleNameSize) == 0) {
				root = bundleRoots[i];
			}
		}
		if (root == NULL) {
			fprintf(stderr, "Unknown bundle in import: %s\n", name);
			return duplicate(name);
		}
		snprintf(joined, sizeof(joined), "%s/%s.wren", root, separator + 1);
	} else {
		char directory[PATH_MAX];
		snprintf(directory, sizeof(directory), "%s", importer);
		char *lastSeparator = strrchr(directory, '/');
		if (lastSeparator != NULL)
			*lastSeparator = '\0';
		else
			snprintf(directory, sizeof(directory), ".");
		if (name[0] == '/')
			snprintf(joined, sizeof(joined), "%s.wren", name);
		else
			snprintf(joined, sizeof(joined), "%s/%s.wren", directory, name);
	}

	char resolved[PATH_MAX];
	if (realpath(joined, resolved) == NULL) {
		fprintf(stderr, "Cannot resolve import \"%s\" from \"%s\" (%s)\n", name, importer, joined);
		return duplicate(joined);
	}
	return duplicate(resolved);
}

static void freeSource(WrenVM *vm, const char *name, struct WrenLoadModuleResult result) {
	(void)vm;
	(void)name;
	free((void *)result.source);
}

static WrenLoadModuleResult loadModule(WrenVM *vm, const char *name) {
	(void)vm;
	WrenLoadModuleResult result = {0};
	char path[PATH_MAX * 2];
	if (isBuiltin(name))
		snprintf(path, sizeof(path), "%s/%s.wren", builtinDirectory, name);
	else
		snprintf(path, sizeof(path), "%s", name);
	result.source = readFile(path);
	result.onComplete = result.source != NULL ? freeSource : NULL;
	return result;
}

static void writeText(WrenVM *vm, const char *text) {
	(void)vm;
	fputs(text, stdout);
}

static void reportError(
	WrenVM *vm, WrenErrorType type, const char *module, int line, const char *message) {
	(void)vm;
	switch (type) {
	case WREN_ERROR_COMPILE:
		fprintf(stderr, "[%s(%d)] [Error] %s\n", module, line, message);
		break;
	case WREN_ERROR_STACK_TRACE:
		fprintf(stderr, "[%s(%d)] in %s\n", module, line, message);
		break;
	case WREN_ERROR_RUNTIME:
		fprintf(stderr, "[Runtime Error] %s\n", message);
		break;
	}
}

int main(int argc, char **argv) {
	if (argc < 3) {
		fprintf(stderr, "Usage: %s <script.wren> <builtin-dir> [--bundle name=dir]...\n", argv[0]);
		return 2;
	}

	builtinDirectory = argv[2];
	for (int i = 3; i < argc; i++) {
		if (strcmp(argv[i], "--bundle") == 0 && i + 1 < argc && bundleCount < MAX_BUNDLES) {
			char *value = duplicate(argv[++i]);
			char *equals = strchr(value, '=');
			if (equals == NULL) {
				fprintf(stderr, "Invalid bundle: %s\n", value);
				return 2;
			}
			*equals = '\0';
			bundleNames[bundleCount] = value;
			bundleRoots[bundleCount] = equals + 1;
			bundleCount++;
		} else {
			fprintf(stderr, "Unknown argument: %s\n", argv[i]);
			return 2;
		}
	}

	char scriptPath[PATH_MAX];
	if (realpath(argv[1], scriptPath) == NULL) {
		fprintf(stderr, "Script does not exist: %s\n", argv[1]);
		return 2;
	}
	char *script = readFile(scriptPath);

	WrenConfiguration configuration;
	wrenInitConfiguration(&configuration);
	configuration.resolveModuleFn = resolveModule;
	configuration.loadModuleFn = loadModule;
	configuration.writeFn = writeText;
	configuration.errorFn = reportError;

	WrenVM *vm = wrenNewVM(&configuration);
	WrenInterpretResult result = wrenInterpret(vm, scriptPath, script);
	wrenFreeVM(vm);
	free(script);

	if (result != WREN_RESULT_SUCCESS) {
		fprintf(stderr, "FAILED\n");
		return 1;
	}
	return 0;
}
