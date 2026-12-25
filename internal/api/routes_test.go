package api

import (
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/gofiber/fiber/v3"
)

func TestHealth(t *testing.T) {
	app := fiber.New()
	RegisterRoutes(app, NewWorkerControl("test", "test"))
	resp, err := app.Test(httptest.NewRequestWithContext(t.Context(), http.MethodGet, "/health", nil))
	if err != nil {
		t.Fatal(err)
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		t.Fatalf("health returned %s", resp.Status)
	}
}
