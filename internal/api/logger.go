package api

import (
	"io"
	"os"
	"strconv"

	"github.com/gofiber/fiber/v3"
	"github.com/gofiber/fiber/v3/middleware/logger"
)

func RequestLogger(out io.Writer) fiber.Handler {
	return logger.New(logger.Config{
		Stream:        out,
		Format:        "${method} status=${status} dur=${latency} bytes=${size} ${pattern}\n",
		ForceColors:   os.Getenv("RISE_LOG_COLOR") == "1" && os.Getenv("NO_COLOR") == "",
		DisableColors: os.Getenv("NO_COLOR") != "",
		CustomTags: map[string]logger.LogFunc{
			"latency": func(buf logger.Buffer, _ fiber.Ctx, data *logger.Data, _ string) (int, error) {
				return buf.WriteString(data.Stop.Sub(data.Start).String())
			},
			"size": func(buf logger.Buffer, c fiber.Ctx, _ *logger.Data, _ string) (int, error) {
				if c.Response().IsBodyStream() {
					return buf.WriteString("-")
				}
				return buf.WriteString(strconv.Itoa(len(c.Response().Body())))
			},
			"pattern": func(buf logger.Buffer, c fiber.Ctx, _ *logger.Data, _ string) (int, error) {
				// An unmatched route can contain a raw stream key or other user input.
				if !c.Matched() {
					return buf.WriteString("<unmatched>")
				}
				return buf.WriteString(c.Route().Path)
			},
		},
	})
}
