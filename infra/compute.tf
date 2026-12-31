locals {
  # POSIX single-quote escape helper so arbitrary secret characters never break
  # shell sourcing or cloud-init YAML syntax.
  bootstrap_env_lines = [
    "TS_AUTH_KEY='${replace(var.tailscale_auth_key, "'", "'\\''")}'",
    "TS_HOSTNAME='${replace(var.tailscale_hostname, "'", "'\\''")}'",
    "TS_TAGS='${replace(var.tailscale_tags, "'", "'\\''")}'",
    "OPENROUTER_API_KEY='${replace(var.openrouter_api_key, "'", "'\\''")}'",
    "OPENROUTER_MODEL='${replace(var.openrouter_model, "'", "'\\''")}'",
    "N8N_ENCRYPTION_KEY='${replace(var.n8n_encryption_key, "'", "'\\''")}'",
    "N8N_OWNER_EMAIL='${replace(var.n8n_owner_email, "'", "'\\''")}'",
    "N8N_OWNER_PASSWORD='${replace(var.n8n_owner_password, "'", "'\\''")}'",
    "N8N_OWNER_FIRST_NAME='${replace(var.n8n_owner_first_name, "'", "'\\''")}'",
    "N8N_OWNER_LAST_NAME='${replace(var.n8n_owner_last_name, "'", "'\\''")}'",
    "HERMES_API_KEY='${replace(var.hermes_api_key, "'", "'\\''")}'",
    "HERMES_DASHBOARD_USERNAME='${replace(var.hermes_dashboard_username, "'", "'\\''")}'",
    "HERMES_DASHBOARD_PASSWORD='${replace(var.hermes_dashboard_password, "'", "'\\''")}'",
    "TELEGRAM_BOT_TOKEN='${replace(var.telegram_bot_token, "'", "'\\''")}'",
    "TELEGRAM_ALLOWED_USERS='${replace(var.telegram_allowed_users, "'", "'\\''")}'",
    "HERMES_IMAGE_TAG='${replace(var.hermes_image_tag, "'", "'\\''")}'",
    "N8N_IMAGE_TAG='${replace(var.n8n_image_tag, "'", "'\\''")}'",
    "TZ='${replace(var.timezone, "'", "'\\''")}'",
  ]

  n8n_workflows = {
    for f in sort(fileset("${path.module}/../app/n8n-workflows", "*.json")) :
    f => chomp(file("${path.module}/../app/n8n-workflows/${f}"))
  }

  hermes_skills = {
    for f in sort(fileset("${path.module}/../app/hermes-skills", "**/*.md")) :
    f => chomp(file("${path.module}/../app/hermes-skills/${f}"))
  }

  cloud_init_rendered = templatefile("${path.module}/templates/cloud-init.yaml.tftpl", {
    timezone             = var.timezone
    bootstrap_env_b64    = base64encode("${join("\n", local.bootstrap_env_lines)}\n")
    docker_compose_raw   = chomp(file("${path.module}/../app/docker-compose.yml"))
    bootstrap_script_raw = chomp(file("${path.module}/../app/scripts/ai-lab-bootstrap.sh"))
    maintain_script_raw  = chomp(file("${path.module}/../app/scripts/ai-lab-maintain.sh"))
    render_config_raw    = chomp(file("${path.module}/../app/scripts/render-config.sh"))
    n8n_workflows        = local.n8n_workflows
    hermes_skills        = local.hermes_skills
  })

  instance_metadata = merge(
    {
      # base64gzip keeps user_data well under OCI's 32 KB metadata limit and is
      # natively decompressed by cloud-init on Ubuntu 24.04.
      user_data = base64gzip(local.cloud_init_rendered)
    },
    var.ssh_public_key != "" ? { ssh_authorized_keys = var.ssh_public_key } : {}
  )
}

resource "oci_core_instance" "lab" {
  availability_domain = local.availability_domain
  compartment_id      = var.oci_compartment_ocid
  display_name        = "${var.project_name}-vm"
  shape               = "VM.Standard.A1.Flex"

  shape_config {
    ocpus         = var.instance_ocpus
    memory_in_gbs = var.instance_memory_gb
  }

  source_details {
    source_type             = "image"
    source_id               = local.ubuntu_image_id
    boot_volume_size_in_gbs = var.boot_volume_size_gb
  }

  create_vnic_details {
    subnet_id                 = oci_core_subnet.public.id
    assign_public_ip          = true
    display_name              = "${var.project_name}-vnic"
    hostname_label            = replace(var.project_name, "-", "")
    assign_private_dns_record = true
  }

  metadata = local.instance_metadata

  # Ignore routine cloud-init secret updates and upstream Ubuntu image refreshes
  # so normal runs never accidentally replace the VM.
  # - Routine config/secret/container updates run in-place via lab-maintain.yml.
  # - Intentional OS / boot-disk rebuilds use infra-apply.yml with replace_instance=true
  #   while the 75 GB persistent volume remains untouched.
  lifecycle {
    ignore_changes = [
      metadata["user_data"],
      source_details[0].source_id,
    ]
  }
}
