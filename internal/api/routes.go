package api

import "github.com/gofiber/fiber/v3"

func RegisterRoutes(app *fiber.App, workers *WorkerControl) {
	app.Get("/health", func(c fiber.Ctx) error {
		return c.SendString("ok")
	})
	app.Get("/health/worker", func(c fiber.Ctx) error {
		state := workers.Status()
		if !state.Connected {
			c.Status(fiber.StatusServiceUnavailable)
		}
		return c.JSON(state)
	})
}
