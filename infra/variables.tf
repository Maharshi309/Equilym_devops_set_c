# Typed inputs for the Parcel Tracking Status API runtime configuration.
# Every value here ends up in generated/service.env, which Docker Compose
# consumes through `env_file`.

variable "app_name" {
  description = "Application name surfaced by GET /info as APP_NAME."
  type        = string
  default     = "parcel-tracking"

  validation {
    condition     = length(trimspace(var.app_name)) > 0
    error_message = "app_name must be a non-empty string."
  }
}

variable "app_env" {
  description = "Deployment environment label surfaced by GET /info as APP_ENV."
  type        = string
  default     = "dev"

  validation {
    condition     = contains(["dev", "test", "staging", "prod"], var.app_env)
    error_message = "app_env must be one of: dev, test, staging, prod."
  }
}

variable "log_level" {
  description = "Application log verbosity."
  type        = string
  default     = "INFO"

  validation {
    condition     = contains(["DEBUG", "INFO", "WARNING", "ERROR"], upper(var.log_level))
    error_message = "log_level must be one of: DEBUG, INFO, WARNING, ERROR."
  }
}

variable "port" {
  description = "TCP port the application listens on. Unprivileged range only."
  type        = number
  default     = 8080

  validation {
    condition     = var.port >= 1024 && var.port <= 65535
    error_message = "port must be an unprivileged port in the range 1024-65535."
  }
}

variable "fail_mode" {
  description = "Readiness kill switch. 1 forces GET /readyz to return HTTP 503."
  type        = number
  default     = 0

  validation {
    condition     = contains([0, 1], var.fail_mode)
    error_message = "fail_mode must be either 0 (ready) or 1 (forced readiness failure)."
  }
}
