package config

type WorkerConfig struct {
	Control ControlConfig
}

func LoadWorker() (WorkerConfig, error) {
	control, err := loadControl("RISE_CONTROL_ADDR")
	if err != nil {
		return WorkerConfig{}, err
	}
	return WorkerConfig{Control: control}, nil
}
