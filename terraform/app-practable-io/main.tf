/**
 * Copyright 2017 Google LLC
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *      http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

provider "google" {
  project = var.project
  region  = var.region

}

provider "google-beta" {
  project = var.project
  region  = var.region
}

# add new certificate before removing old certificate
# steps:
# add new cert here, apply
# add new cert to load balancer, apply
# remove old cert from load balancer, apply
# remove old cert from here, apply

# (previous approach) comment out to update cert (also modify load balancer to not use ssl, temporarily)
resource "google_compute_ssl_certificate" "certificate-2" {
  name = "${var.network_name}-cert-2"
  # create symlinks in project dir to actual key & cert
  private_key = file("${path.module}/ssl-cert-2025-08.key")
  certificate = file("${path.module}/ssl-cert-2025-08.pem")
}

resource "google_compute_ssl_certificate" "certificate-3" {
  name = "${var.network_name}-cert-3"
  # create symlinks in project dir to actual key & cert
  private_key = file("${path.module}/ssl-cert-2026-01.key")
  certificate = file("${path.module}/ssl-cert-2026-01.pem")
}

resource "google_compute_ssl_certificate" "certificate-4" {
  name = "${var.network_name}-cert-4"
  # create symlinks in project dir to actual key & cert
  private_key = file("${path.module}/ssl-cert-2026-12.key")
  certificate = file("${path.module}/ssl-cert-2026-12.pem")
}



resource "google_compute_router" "default" {
  name = "lb-https-redirect-router"
  #network = google_compute_network.default.self_link
  network = "default"
  region  = var.region
}

module "cloud-nat" {
  source     = "terraform-google-modules/cloud-nat/google"
  version    = "~> 2.2"
  router     = google_compute_router.default.name
  project_id = var.project
  region     = var.region
  name       = "cloud-nat-lb-https-redirect"
}

data "template_file" "group-startup-script" {
  template = file(format("%s/gceme.sh.tpl", path.module))

  vars = {
    PROXY_PATH = ""
  }
}

locals {
  # Google Front End / load balancer proxies and health checkers.
  # https://cloud.google.com/load-balancing/docs/health-check-concepts#ip-ranges
  google_lb_ranges = ["130.211.0.0/22", "35.191.0.0/16"]

  # Identity-Aware Proxy TCP forwarding (gcloud compute ssh --tunnel-through-iap,
  # console "SSH" button).
  iap_tcp_range = ["35.235.240.0/20"]

  # University of Edinburgh ranges (also used by the monitoring Cloud Armor policy).
  uoe_ranges = [
    "129.215.0.0/16",

    # 192.41.103.0 - 192.41.131.255 as minimal CIDRs
    "192.41.103.0/24",
    "192.41.104.0/21",
    "192.41.112.0/21",
    "192.41.120.0/22",
    "192.41.124.0/23",
    "192.41.126.0/24",
    "192.41.127.0/24",
    "192.41.128.0/22",
  ]
}

resource "google_compute_firewall" "default" {
  name    = "web-firewall"
  network = "default"


  allow {
    protocol = "tcp"
    ports    = ["80"]
  }

  # Port 80 is only reachable via the HTTPS load balancer (TLS terminates there).
  # Previously 0.0.0.0/0, which let anyone bypass the LB and hit nginx directly
  # on each VM's external IP.
  source_ranges = local.google_lb_ranges
  target_tags   = ["http-server"]
}

# SSH: previously the hand-made GCP default rule "default-allow-ssh" allowed
# 0.0.0.0/0 to every instance. Now managed here.
# Off-site admin and Ansible go through IAP; on-campus machines can still SSH directly.
#
# Bring the existing rule under Terraform before the first apply (Terraform >= 1.5
# uses the import block below; on older versions delete the block and run:
#   terraform import google_compute_firewall.ssh projects/app-practable-io-alpha/global/firewalls/default-allow-ssh
import {
  to = google_compute_firewall.ssh
  id = "projects/app-practable-io-alpha/global/firewalls/default-allow-ssh"
}

resource "google_compute_firewall" "ssh" {
  name        = "default-allow-ssh"
  network     = "default"
  description = "SSH from IAP and UoE only"
  priority    = 65534
  direction   = "INGRESS"

  allow {
    protocol = "tcp"
    ports    = ["22"]
  }

  source_ranges = concat(local.iap_tcp_range, local.uoe_ranges)
}

data "google_compute_image" "ubuntu_image" {
  name = "ubuntu-2004-focal-v20230715"
  #family  = "ubuntu-2004-focal-lts" 
  project = "ubuntu-os-cloud"
}

data "google_compute_image" "ubuntu_image_ed0" {
  name    = "ubuntu-2004-focal-v20230918"
  project = "ubuntu-os-cloud"
}

data "google_compute_image" "ubuntu_image_ed-dev-ui" {
  name    = "ubuntu-2004-focal-v20230918"
  project = "ubuntu-os-cloud"
}

data "google_compute_image" "ubuntu_image_ed-log-dev" {
  name    = "ubuntu-2004-focal-v20230918"
  project = "ubuntu-os-cloud"
}

data "google_compute_image" "ubuntu_image_default" {
  name    = "ubuntu-2004-focal-v20230918"
  project = "ubuntu-os-cloud"
}

resource "google_compute_address" "static-dev" {
  name   = "ipv4-address-dev"
  region = var.region
}
resource "google_compute_address" "static-ed0" {
  name   = "ipv4-address-ed0"
  region = var.region
}

resource "google_compute_address" "static-ed-dev-ui" {
  name   = "ipv4-address-ed-dev-ui"
  region = var.region
}

resource "google_compute_address" "static-ed-log-dev" {
  name   = "ipv4-address-ed-log-dev"
  region = var.region
}

resource "google_compute_address" "static-default" {
  name   = "ipv4-address-default"
  region = var.region
}

resource "google_compute_instance" "dev_vm" {
  name                      = "app-practable-io-alpha-dev"
  machine_type              = "e2-small"
  zone                      = var.zone
  allow_stopping_for_update = true
  tags                      = ["http-server"]
  lifecycle {
    #create_before_destroy = true
  }

  boot_disk {
    initialize_params {
      image = data.google_compute_image.ubuntu_image.self_link
      size  = 24
    }
  }

  network_interface {
    network = "default"
    access_config {
      nat_ip = google_compute_address.static-dev.address
    }
  }
}

resource "google_compute_instance" "ed-dev-ui_vm" {
  name                      = "app-practable-io-alpha-ed-dev-ui"
  machine_type              = "e2-small"
  zone                      = var.zone
  allow_stopping_for_update = true
  tags                      = ["http-server"]
  lifecycle {
    create_before_destroy = true
  }

  boot_disk {
    initialize_params {
      image = data.google_compute_image.ubuntu_image_ed-dev-ui.self_link
      size  = 18
    }
  }

  network_interface {
    network = "default"
    access_config {
      nat_ip = google_compute_address.static-ed-dev-ui.address
    }
  }
}

resource "google_compute_instance" "ed0_vm" {
  name                      = "app-practable-io-alpha-ed0"
  machine_type              = "e2-small"
  zone                      = var.zone
  allow_stopping_for_update = true
  tags                      = ["http-server"]
  lifecycle {
    #create_before_destroy = true
  }

  boot_disk {
    initialize_params {
      image = data.google_compute_image.ubuntu_image_ed0.self_link
      size  = 24
    }
  }

  network_interface {
    network = "default"
    access_config {
      nat_ip = google_compute_address.static-ed0.address
    }
  }

  service_account {
    # Google recommends custom service accounts with `cloud-platform` scope with
    # specific permissions granted via IAM Roles.
    # This approach lets you avoid embedding secret keys or user credentials
    # in your instance, image, or app code
    email  = "469911504726-compute@developer.gserviceaccount.com"
    scopes = ["cloud-platform"]
  }

}

resource "google_compute_instance" "ed-log-dev_vm" {
  labels = {
    "goog-ops-agent-policy" = "v2-x86-template-1-3-0"
  }
  metadata = {
    "enable-osconfig" = "TRUE"
  }
  name                      = "app-practable-io-alpha-ed-log-dev"
  machine_type              = "e2-standard-2"
  zone                      = var.zone
  allow_stopping_for_update = true
  tags                      = ["http-server"]
  lifecycle {
    create_before_destroy = true
  }

  boot_disk {
    initialize_params {
      image = data.google_compute_image.ubuntu_image_ed-log-dev.self_link
      size  = 18
    }
  }

  network_interface {
    network = "default"
    access_config {
      nat_ip = google_compute_address.static-ed-log-dev.address
    }
  }

  service_account {
    # Google recommends custom service accounts with `cloud-platform` scope with
    # specific permissions granted via IAM Roles.
    # This approach lets you avoid embedding secret keys or user credentials
    # in your instance, image, or app code
    email  = "469911504726-compute@developer.gserviceaccount.com"
    scopes = ["cloud-platform"]
  }
}

resource "google_compute_instance" "default_vm" {
  name                      = "app-practable-io-alpha-default"
  machine_type              = "e2-micro"
  zone                      = var.zone
  allow_stopping_for_update = true
  tags                      = ["http-server"]
  lifecycle {
    create_before_destroy = true
  }

  boot_disk {
    initialize_params {
      image = data.google_compute_image.ubuntu_image_default.self_link
    }
  }

  network_interface {
    network = "default"
    access_config {
      nat_ip = google_compute_address.static-default.address
    }
  }

  service_account {
    # Google recommends custom service accounts with `cloud-platform` scope with
    # specific permissions granted via IAM Roles.
    # This approach lets you avoid embedding secret keys or user credentials
    # in your instance, image, or app code
    email  = "469911504726-compute@developer.gserviceaccount.com"
    scopes = ["cloud-platform"]
  }
}

#https://stackoverflow.com/questions/65313133/error-invalid-instance-urls-resource-google-compute-instance-group-t-compute
resource "google_compute_instance_group" "dev" {
  name        = "instance-group-dev"
  description = "instance group for dev path"

  instances = ["${google_compute_instance.dev_vm.self_link}"]

  lifecycle {
    create_before_destroy = true
  }
  named_port {
    name = "http"
    port = "80"
  }

  zone = var.zone
}

resource "google_compute_instance_group" "ed0" {
  name        = "instance-group-ed0"
  description = "instance group for ed0 path"

  #instances =  ["${google_compute_instance.ed0_vm.self_link}"] 
  instances = ["${google_compute_instance.ed0-alternate_vm.self_link}"]

  lifecycle {
    #create_before_destroy = true
  }
  named_port {
    name = "http"
    port = "80"
  }

  zone = var.zone
}

resource "google_compute_instance_group" "ed-dev-ui" {
  name        = "instance-group-ed-dev-ui"
  description = "instance group for ed-dev-ui path"

  instances = ["${google_compute_instance.ed-dev-ui_vm.self_link}"]

  lifecycle {
    #create_before_destroy = true
  }
  named_port {
    name = "http"
    port = "80"
  }

  zone = var.zone
}

resource "google_compute_instance_group" "ed-log-dev" {
  name        = "instance-group-ed-log-dev"
  description = "instance group for ed-log-dev path"

  instances = ["${google_compute_instance.ed-log-dev_vm.self_link}"]

  lifecycle {
    #create_before_destroy = true
  }
  named_port {
    name = "http"
    port = "80"
  }

  zone = var.zone
}

resource "google_compute_instance_group" "ed-log" {
  name        = "instance-group-ed-log"
  description = "instance group for ed-log path"

  instances = ["${google_compute_instance.ed-log_vm.self_link}"]

  lifecycle {
    #create_before_destroy = true
  }
  named_port {
    name = "http"
    port = "80"
  }

  zone = var.zone
}

resource "google_compute_instance_group" "default" {
  name        = "instance-group-default"
  description = "instance group for default path"

  instances = ["${google_compute_instance.default_vm.self_link}"]

  lifecycle {
    #create_before_destroy = true
  }
  named_port {
    name = "http"
    port = "80"
  }

  zone = var.zone
}




module "gce-lb-http" {
  source            = "GoogleCloudPlatform/lb-http/google"
  version           = "~> 9.0"
  name              = "ci-https-redirect"
  project           = var.project
  target_tags       = [var.network_name]
  firewall_networks = ["default"]


  ssl = true
  # Add new certificate before removing old certificate (do terraform apply after adding new cert)
  #ssl_certificates     = [google_compute_ssl_certificate.certificate-2.self_link, google_compute_ssl_certificate.certificate-3.self_link]
  # this is the new certificate
  ssl_certificates = [google_compute_ssl_certificate.certificate-3.self_link]

  use_ssl_certificates = true
  https_redirect       = true

  # see https://cloud.google.com/load-balancing/docs/https/ext-http-lb-tf-module-examples
  url_map        = google_compute_url_map.urlmap.self_link
  create_url_map = false

  backends = {
    default = {
      protocol    = "HTTP"
      port        = 80
      port_name   = "http"
      timeout_sec = 10
      enable_cdn  = false

      health_check = {
        request_path = "/"
        port         = 80
      }

      log_config = {
        enable = false
      }

      groups = [
        {
          group = google_compute_instance_group.default.id
        }
      ]
      iap_config = {
        enable = false
      }
    }
    dev = {
      protocol              = "HTTP"
      load_balancing_scheme = "EXTERNAL"
      port                  = 80
      port_name             = "http"
      # this sets the maximum websocket connection time to 1 year
      # keepalives do not extend this (it seems)
      timeout_sec = 31536000
      enable_cdn  = false

      health_check = {
        check_interval_sec = 2
        timeout_sec        = 1
        request_path       = "/dev/"
        port               = 80
        logging            = true
      }

      log_config = {
        enable = true
      }

      groups = [
        {
          group = google_compute_instance_group.dev.id
        }
      ]
      iap_config = {
        enable = false
      }
    }

    ed0 = {
      protocol              = "HTTP"
      load_balancing_scheme = "EXTERNAL"
      port                  = 80
      port_name             = "http"
      # this sets the maximum websocket connection time to 1 year
      # keepalives do not extend this (it seems)
      timeout_sec = 31536000
      enable_cdn  = false

      health_check = {
        check_interval_sec = 2
        timeout_sec        = 1
        request_path       = "/ed0/"
        port               = 80
        logging            = true
      }

      log_config = {
        enable = true
      }

      groups = [
        {
          group = google_compute_instance_group.ed0.id
        }
      ]
      iap_config = {
        enable = false
      }
    }
    ed-dev-ui = {
      protocol              = "HTTP"
      load_balancing_scheme = "EXTERNAL"
      port                  = 80
      port_name             = "http"
      # this sets the maximum websocket connection time to 1 year
      # keepalives do not extend this (it seems)
      timeout_sec = 31536000
      enable_cdn  = false

      health_check = {
        check_interval_sec = 2
        timeout_sec        = 1
        request_path       = "/ed-dev-ui/"
        port               = 80
        logging            = true
      }

      log_config = {
        enable = true
      }

      groups = [
        {
          group = google_compute_instance_group.ed-dev-ui.id
        }
      ]
      iap_config = {
        enable = false
      }
    }
    ed-log-dev = {
      protocol              = "HTTP"
      load_balancing_scheme = "EXTERNAL"
      port                  = 80
      port_name             = "http"
      # this sets the maximum websocket connection time to 1 year
      # keepalives do not extend this (it seems)
      timeout_sec = 31536000
      enable_cdn  = false

      health_check = {
        check_interval_sec = 2
        timeout_sec        = 1
        request_path       = "/ed-log-dev/"
        port               = 80
        logging            = true
      }

      log_config = {
        enable = true
      }

      groups = [
        {
          group = google_compute_instance_group.ed-log-dev.id
        }
      ]
      iap_config = {
        enable = false
      }
    }
    ed-log = {
      protocol              = "HTTP"
      load_balancing_scheme = "EXTERNAL"
      port                  = 80
      port_name             = "http"
      # this sets the maximum websocket connection time to 1 year
      # keepalives do not extend this (it seems)
      timeout_sec = 31536000
      enable_cdn  = false

      health_check = {
        check_interval_sec = 2
        timeout_sec        = 1
        request_path       = "/ed-log/"
        port               = 80
        logging            = true
      }

      log_config = {
        enable = true
      }

      groups = [
        {
          group = google_compute_instance_group.ed-log.id
        }
      ]
      iap_config = {
        enable = false
      }
    }
    ed1 = {
      protocol              = "HTTP"
      load_balancing_scheme = "EXTERNAL"
      port                  = 80
      port_name             = "http"
      # Relay and Jump use long-lived WebSocket connections.
      timeout_sec = 31536000
      enable_cdn  = false

      health_check = {
        check_interval_sec  = 5
        timeout_sec         = 2
        healthy_threshold   = 2
        unhealthy_threshold = 3
        request_path        = "/ed1/healthz"
        port                = 80
        logging             = true
      }

      log_config = {
        enable = true
      }

      groups = [
        {
          group = google_compute_instance_group.ed1.id
        }
      ]

      iap_config = {
        enable = false
      }
    }
    monitoring = {
      protocol              = "HTTP"
      load_balancing_scheme = "EXTERNAL"
      port                  = 80
      port_name             = "http"
      timeout_sec           = 10
      enable_cdn            = false

      health_check = {
        request_path = "/healthz"
        port         = 80
        logging      = true
      }

      log_config = {
        enable = true
      }

      groups = [
        {
          group = google_compute_instance_group.monitoring.id
        }
      ]

      iap_config = {
        enable = false
      }

      # Cloud Armor allowlist
      #security_policy = google_compute_security_policy.monitoring_allow_uoe.self_link
    }
    runner = {
      protocol              = "HTTP"
      load_balancing_scheme = "EXTERNAL"
      port                  = 80
      port_name             = "http"
      timeout_sec           = 10
      enable_cdn            = false

      health_check = {
        request_path = "/healthz"
        port         = 80
        logging      = true
      }

      log_config = {
        enable = true
      }

      groups = [
        {
          group = google_compute_instance_group.runner.id
        }
      ]

      iap_config = {
        enable = false
      }
    }
  }
}


resource "google_compute_url_map" "urlmap" {
  name        = "urlmap"
  description = "a description"

  default_service = module.gce-lb-http.backend_services["default"].self_link

  host_rule {
    hosts        = ["app.practable.io"]
    path_matcher = "allpaths"
  }

  path_matcher {
    name            = "allpaths"
    default_service = module.gce-lb-http.backend_services["default"].self_link

    path_rule {
      paths = [
        "/dev",
        "/dev/*"
      ]
      service = module.gce-lb-http.backend_services["dev"].self_link
    }

    path_rule {
      paths = [
        "/ed0",
        "/ed0/*"
      ]
      service = module.gce-lb-http.backend_services["ed0"].self_link
    }
    path_rule {
      paths = [
        "/ed-dev-ui",
        "/ed-dev-ui/*"
      ]
      service = module.gce-lb-http.backend_services["ed-dev-ui"].self_link
    }
    path_rule {
      paths = [
        "/ed-log-dev",
        "/ed-log-dev/*"
      ]
      service = module.gce-lb-http.backend_services["ed-log-dev"].self_link
    }
    path_rule {
      paths = [
        "/ed-log",
        "/ed-log/*"
      ]
      service = module.gce-lb-http.backend_services["ed-log"].self_link
    }

    path_rule {
      paths = [
        "/monitoring",
        "/monitoring/*"
      ]
      service = module.gce-lb-http.backend_services["monitoring"].self_link
    }

    path_rule {
      paths = [
        "/runner",
        "/runner/*"
      ]
      service = module.gce-lb-http.backend_services["runner"].self_link
    }

    # Keep new rules at the end: path_rule is an ordered Terraform block, so
    # inserting one earlier makes an otherwise harmless plan look as if every
    # subsequent route is changing.
    path_rule {
      paths = [
        "/ed1",
        "/ed1/*"
      ]
      service = module.gce-lb-http.backend_services["ed1"].self_link
    }

  }
}

#https://cloud.google.com/docs/terraform/resource-management/store-state
resource "random_id" "bucket_prefix" {
  byte_length = 8
}

resource "google_storage_bucket" "default" {
  name          = "${random_id.bucket_prefix.hex}-bucket-tfstate"
  force_destroy = false
  location      = "EUROPE-WEST2"
  storage_class = "STANDARD"
  versioning {
    enabled = true
  }
  #encryption {
  #  default_kms_key_name = google_kms_crypto_key.terraform_state_bucket.id
  #}
  #depends_on = [
  #  google_project_iam_member.default
  #]
}

# ed0-alternate is for leap-frogging changes in the production server
# ed0 and ed0-alternate will alternately be updated and made live
data "google_compute_image" "ubuntu_image_ed0-alternate" {
  name    = "ubuntu-2404-noble-amd64-v20241219"
  project = "ubuntu-os-cloud"
}

resource "google_compute_address" "static-ed0-alternate" {
  name   = "ipv4-address-ed0-alternate"
  region = var.region
}

resource "google_compute_instance" "ed0-alternate_vm" {
  labels = {
    "goog-ops-agent-policy" = "v2-x86-template-1-4-0"
  }
  metadata = {
    "enable-osconfig" = "TRUE"
  }
  name                      = "app-practable-io-alpha-ed0-alternate"
  machine_type              = "e2-standard-4"
  zone                      = var.zone
  allow_stopping_for_update = true
  tags                      = ["http-server"]
  boot_disk {
    initialize_params {
      image = data.google_compute_image.ubuntu_image_ed0-alternate.self_link
      size  = 24
    }
  }

  network_interface {
    network = "default"
    access_config {
      nat_ip = google_compute_address.static-ed0-alternate.address
    }
  }

  service_account {
    # Google recommends custom service accounts with `cloud-platform` scope with
    # specific permissions granted via IAM Roles.
    # This approach lets you avoid embedding secret keys or user credentials
    # in your instance, image, or app code
    email  = "469911504726-compute@developer.gserviceaccount.com"
    scopes = ["cloud-platform"]
  }
}


# ed-log is for production analytics
data "google_compute_image" "ubuntu_image_ed-log" {
  name    = "ubuntu-2404-noble-amd64-v20241219"
  project = "ubuntu-os-cloud"
}

resource "google_compute_address" "static-ed-log" {
  name   = "ipv4-address-ed-log"
  region = var.region
}

resource "google_compute_instance" "ed-log_vm" {
  labels = {
    "goog-ops-agent-policy" = "v2-x86-template-1-4-0"
  }
  metadata = {
    "enable-osconfig" = "TRUE"
  }
  name         = "app-practable-io-alpha-ed-log"
  machine_type = "e2-small"
  zone         = var.zone
  tags         = ["http-server"]
  boot_disk {
    initialize_params {
      image = data.google_compute_image.ubuntu_image_ed-log.self_link
      size  = 18
    }
  }

  network_interface {
    network = "default"
    access_config {
      nat_ip = google_compute_address.static-ed-log.address
    }
  }

  service_account {
    # Google recommends custom service accounts with `cloud-platform` scope with
    # specific permissions granted via IAM Roles.
    # This approach lets you avoid embedding secret keys or user credentials
    # in your instance, image, or app code
    email  = "469911504726-compute@developer.gserviceaccount.com"
    scopes = ["cloud-platform"]
  }
}


# Adding prometheus and grafana instance

data "google_compute_image" "ubuntu_image_monitoring" {
  name    = "ubuntu-2404-noble-amd64-v20241219"
  project = "ubuntu-os-cloud"
}

resource "google_compute_address" "static-monitoring" {
  name   = "ipv4-address-monitoring"
  region = var.region
}

resource "google_compute_disk" "prometheus_data" {
  name = "prometheus-data"
  type = "pd-balanced"
  zone = var.zone
  size = 50
}

resource "google_compute_instance" "monitoring_vm" {
  name                      = "app-practable-io-alpha-monitoring"
  machine_type              = "e2-small"
  zone                      = var.zone
  allow_stopping_for_update = true

  # Important: do NOT use "http-server" here unless you want your existing
  # web-firewall (0.0.0.0/0 -> 80) to apply.
  # to allow health checks, allow "tf-lb-https-redirect-nat"
  tags = ["monitoring", "tf-lb-https-redirect-nat"]

  # Optional: keep consistent with your newer instances
  metadata = {
    "enable-osconfig" = "TRUE"
  }

  boot_disk {
    initialize_params {
      image = data.google_compute_image.ubuntu_image_monitoring.self_link
      size  = 20
      type  = "pd-balanced"
    }
  }

  # Prometheus TSDB disk (mount via Ansible at /var/lib/prometheus)
  attached_disk {
    source      = google_compute_disk.prometheus_data.id
    device_name = "prometheus-data"
  }

  network_interface {
    network = "default"
    access_config {
      nat_ip = google_compute_address.static-monitoring.address
    }
  }

  service_account {
    email  = "469911504726-compute@developer.gserviceaccount.com"
    scopes = ["cloud-platform"]
  }

  lifecycle {
    create_before_destroy = true
  }
}

resource "google_compute_instance_group" "monitoring" {
  name        = "instance-group-monitoring"
  description = "instance group for /monitoring path"

  instances = [google_compute_instance.monitoring_vm.self_link]

  named_port {
    name = "http"
    port = 80
  }

  zone = var.zone
}

resource "google_compute_security_policy" "monitoring_allow_uoe" {
  name        = "monitoring-allow-uoe"
  description = "Allow /monitoring/* only from UoE IP ranges"

  rule {
    priority    = 1000
    description = "Allow UoE ranges"
    match {
      versioned_expr = "SRC_IPS_V1"
      config {
        src_ip_ranges = local.uoe_ranges
      }
    }
    action = "allow"
  }

  rule {
    priority    = 2147483647
    description = "Default deny"
    match {
      versioned_expr = "SRC_IPS_V1"
      config {
        src_ip_ranges = ["*"]
      }
    }
    action = "deny(403)"
  }
}

# Task-runner instance

data "google_compute_image" "ubuntu_image_runner" {
  name    = "ubuntu-2404-noble-amd64-v20241219"
  project = "ubuntu-os-cloud"
}

resource "google_compute_address" "static-runner" {
  name   = "ipv4-address-runner"
  region = var.region
}

resource "google_compute_disk" "runner_data" {
  name = "runner-data"
  type = "pd-balanced"
  zone = var.zone
  size = 50
}

resource "google_compute_instance" "runner_vm" {
  name                      = "app-practable-io-alpha-runner"
  machine_type              = "e2-small"
  zone                      = var.zone
  allow_stopping_for_update = true

  # Important: do NOT use "http-server" here unless you want your existing
  # web-firewall (0.0.0.0/0 -> 80) to apply.
  # to allow health checks, allow "tf-lb-https-redirect-nat"
  tags = ["runner", "tf-lb-https-redirect-nat"]

  # Optional: keep consistent with your newer instances
  metadata = {
    "enable-osconfig" = "TRUE"
  }

  boot_disk {
    initialize_params {
      image = data.google_compute_image.ubuntu_image_runner.self_link
      size  = 20
      type  = "pd-balanced"
    }
  }

  # Runner  disk (mount via Ansible at /var/lib/runner)
  attached_disk {
    source      = google_compute_disk.runner_data.id
    device_name = "runner-data"
  }

  network_interface {
    network = "default"
    access_config {
      nat_ip = google_compute_address.static-runner.address
    }
  }

  service_account {
    email  = "469911504726-compute@developer.gserviceaccount.com"
    scopes = ["cloud-platform"]
  }

  lifecycle {
    create_before_destroy = true
  }
}

resource "google_compute_instance_group" "runner" {
  name        = "instance-group-runner"
  description = "instance group for /runner path"

  instances = [google_compute_instance.runner_vm.self_link]

  named_port {
    name = "http"
    port = 80
  }

  zone = var.zone
}
