data "oci_budget_budgets" "all" {
  compartment_id = var.tenancy_ocid
  target_type    = "ALL"
}
