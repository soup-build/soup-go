package textutil

// SetShoutSuffix is only compiled into the test variant of this package. The external test
// reaches it while also importing greet, which forces greet to be recompiled against the
// test variant ("greet [textutil.test]").
func SetShoutSuffix(s string) (restore func()) {
	old := shoutSuffix
	shoutSuffix = s
	return func() { shoutSuffix = old }
}
