variable "resource_group_name" {
  description = "Name of the resource group"
  type        = string
}

variable "location" {
  description = "Azure region"
  type        = string
}

variable "vnet_name" {
  description = "Name of the Virtual Network"
  type        = string
}

variable "address_space" {
  description = "Address space for the Virtual Network"
  type        = list(string)
}

variable "subnets" {
  description = "Map of subnets to create with address prefixes"
  type = map(object({
    address_prefix = string
    associate_nsg  = optional(bool, true)
  }))
}

variable "nsg_name" {
  description = "Name of the Network Security Group"
  type        = string
  default     = "nsg-default"
}

variable "allowed_ssh_cidr" {
  description = "CIDR allowed to SSH (e.g. admin IP/32). Null (default) = no SSH rule is created."
  type        = string
  default     = null
}

variable "allow_http" {
  description = "Create an inbound Allow-HTTP (80) rule, needed to reach the app through the AKS load balancer."
  type        = bool
  default     = true
}

variable "tags" {
  description = "Tags to apply to network resources"
  type        = map(string)
  default     = {}
}
