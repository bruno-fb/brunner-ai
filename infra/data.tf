data "oci_identity_availability_domains" "ads" {
  compartment_id = var.oci_tenancy_ocid
}

data "oci_core_images" "ubuntu_arm64" {
  compartment_id           = var.oci_compartment_ocid
  operating_system         = "Canonical Ubuntu"
  operating_system_version = "24.04"
  shape                    = "VM.Standard.A1.Flex"

  sort_by    = "TIMECREATED"
  sort_order = "DESC"
}

locals {
  availability_domain = data.oci_identity_availability_domains.ads.availability_domains[
    var.availability_domain_index
  ].name

  ubuntu_image_id = try(
    data.oci_core_images.ubuntu_arm64.images[0].id,
    null
  )
}

lifecycle {
  precondition {
    condition     = local.ubuntu_image_id != null
    error_message = "No compatible Ubuntu 24.04 ARM64 image was found in this OCI region and compartment."
  }
}