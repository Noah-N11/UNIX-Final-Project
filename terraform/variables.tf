variable "project_id" {
  description = "GCP project ID"
  type        = string
}

variable "region" {
  description = "GCP deployment region"
  type        = string
  default     = "us-central1"
}

variable "network_name" {
  description = "Name of the project VPC"
  type        = string
  default     = "ai-project-vpc"
}

variable "subnet_name" {
  description = "Name of the project subnet"
  type        = string
  default     = "ai-project-subnet"
}

variable "subnet_cidr" {
  description = "Subnet IP address range"
  type        = string
  default     = "10.10.0.0/20"
}

variable "zone_ai_1" {
  description = "Zone for AI replica 1"
  type        = string
  default     = "us-central1-a"
}

variable "zone_ai_2" {
  description = "Zone for AI replica 2"
  type        = string
  default     = "us-central1-b"
}

variable "zone_db" {
  description = "Zone for database VM"
  type        = string
  default     = "us-central1-c"
}

variable "repo_url" {
  description = "GitHub repository URL"
  type        = string
  default     = "https://github.com/Noah-N11/UNIX-Final-Project.git"
}

variable "zone" {
  description = "Default GCP zone for AI VM"
  type        = string
  default     = "us-central1-a"
}
