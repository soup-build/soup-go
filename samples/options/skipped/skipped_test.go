package skipped

import "testing"

func TestAlwaysFails(t *testing.T) {
	t.Fatal("this test is listed under Tests.SkipRun and must not be run")
}
