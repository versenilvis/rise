package config

type PostgresConfig struct {
	Host     string
	Port     uint16
	Password string `json:"-"`
}

func loadPostgres() (PostgresConfig, error) {
	password, err := required("POSTGRES_PASSWORD")
	if err != nil {
		return PostgresConfig{}, err
	}
	host, err := envHost("POSTGRES_HOST", "127.0.0.1")
	if err != nil {
		return PostgresConfig{}, err
	}
	port, err := envPort("POSTGRES_PORT", 15432)
	if err != nil {
		return PostgresConfig{}, err
	}
	return PostgresConfig{Host: host, Port: port, Password: password}, nil
}
