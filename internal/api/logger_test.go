package api

import (
	"bytes"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/gofiber/fiber/v3"
)

func TestRequestLogger(t *testing.T) {
	t.Setenv("NO_COLOR", "1")
	var logs bytes.Buffer
	app := fiber.New()
	app.Use(RequestLogger(&logs))
	app.Post("/streams/:id", func(c fiber.Ctx) error { return c.SendString("ok") })
	for _, tc := range []struct{ path, pattern, status string }{
		{"/streams/private-id", "/streams/:id", "200"},
		{"/unknown/private-id", "<unmatched>", "404"},
	} {
		logs.Reset()
		req := httptest.NewRequestWithContext(t.Context(), http.MethodPost, tc.path+"?token=private-query", strings.NewReader("private-body"))
		req.Header.Set("Authorization", "Bearer private-token")
		res, err := app.Test(req)
		if err != nil {
			t.Fatal(err)
		}
		if err := res.Body.Close(); err != nil {
			t.Fatal(err)
		}
		line := logs.String()
		for _, part := range []string{"POST", "status=" + tc.status, tc.pattern, "dur=", "bytes="} {
			if !strings.Contains(line, part) {
				t.Errorf("missing %s in %q", part, line)
			}
		}
		if tc.status == "200" && !strings.Contains(line, "bytes=2 ") {
			t.Errorf("wrong buffered response size in %q", line)
		}
		if strings.Contains(line, "private") {
			t.Error("logged sensitive request data")
		}
	}
}
