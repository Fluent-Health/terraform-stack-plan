# Shaped like a real monorepo config: the same kinds of blocks, patterns and
# phases. Names, uniqueness units, keys and reasons are invented.
classification {
  default {
    name = "safe"
    icon = "✅"
  }
  preset "iam" {
    icon            = "🔐"
    emit_attributes = ["project"]
    derive "project" {
      resource_type_pattern = "^google_storage_(bucket|managed_folder)_iam_"
      from_attribute        = "bucket"
      pattern               = "^(?:b/)?(?P<value>acme-[a-z0-9]+-(?:svc|host))-"
    }
    derive "project" {
      resource_type_pattern = "^google_artifact_registry_repository_iam_"
      from_attribute        = "repository"
      pattern               = "^projects/(?P<value>[^/]+)/locations/"
    }
  }
  rule "destructive" {
    icon      = "💣"
    actions   = ["delete"]
    min_count = 1
  }

  rule "scc-notification" {
    icon                  = "🔐"
    resource_type_pattern = "^google_scc_v2_project_notification_config$"
    actions               = ["create"]
    emit_attributes       = ["project"]
    derive "project" {
      from_attribute = "pubsub_topic"
      pattern        = "^projects/(?P<value>[^/]+)/topics/"
    }
  }
}

class "iam" {
  backend     = "gcp-pam"
  entitlement = "iam-applier-elevation"
  required    = true
}

class "scc-notification" {
  backend     = "gcp-pam"
  entitlement = "iam-applier-elevation"
  required    = true
}

links {
  resource = "https://github.com/example-org/monorepo/blob/{sha}/{file}#L{line}"
  stack    = "https://github.com/example-org/monorepo/tree/{sha}/{stack_dir}"
  header {
    label = "Cloud Build #{build_id}"
    url   = "https://console.cloud.google.com/cloud-build/builds;region={location}/{build_id}?project={project}"
  }
  header {
    label = "PR #{pr}"
    url   = "https://github.com/example-org/monorepo/pull/{pr}"
  }
}

cache {
  prefix = "monorepo/tf-plugins/v2"
}

progress {
  plan {
    phase "warming" {}
    phase "linting" {}
    phase "planning" {}
    phase "classify" {}
    phase "report" {}
  }
  apply {
    phase "warming" {}
    phase "moves" {}
    phase "applying" {}
    phase "report" {}
    phase "verifying" {}
  }
}

env_uniqueness {
  protected_tier         = "prod"
  project_token_template = "acme-{env}-svc"

  source {
    tier_input = "tier_class"
  }

  allow {
    unit   = "group/comp01/instances/comp01"
    key    = "setting_01"
    envs   = ["prod"]
    reason = "Shared across environments by design (reviewed)."
  }
  allow {
    unit   = "group/comp02/instances/comp02"
    key    = "k0.setting_02"
    envs   = ["dev", "test", "stage", "prod"]
    reason = "Shared across environments by design (reviewed)."
  }
  allow {
    unit   = "group/comp03/instances/comp03"
    key    = "k0.setting_03"
    envs   = ["dev", "test", "stage", "prod"]
    reason = "Shared across environments by design (reviewed)."
  }
  allow {
    unit   = "group/comp04/instances/comp04"
    key    = "k0.k1.setting_04"
    envs   = ["dev", "test", "stage", "prod"]
    reason = "Shared across environments by design (reviewed)."
  }
  allow {
    unit   = "group/comp05/instances/comp05"
    key    = "k0.k1.setting_05"
    envs   = ["dev", "test", "stage", "prod"]
    reason = "Shared across environments by design (reviewed)."
  }
  allow {
    unit   = "group/comp06/instances/comp06"
    key    = "k0.k1.setting_06"
    envs   = ["dev", "test", "stage", "prod"]
    reason = "Shared across environments by design (reviewed)."
  }
  allow {
    unit   = "group/comp07/instances/comp07"
    key    = "k0.setting_07"
    envs   = ["dev"]
    reason = "Shared across environments by design (reviewed)."
  }
  allow {
    unit   = "group/comp08/instances/comp08"
    key    = "setting_08"
    envs   = ["dev", "test", "stage", "prod"]
    reason = "Shared across environments by design (reviewed)."
  }
  allow {
    unit   = "group/comp09/instances/comp09"
    key    = "setting_09"
    envs   = ["dev", "test", "stage", "prod"]
    reason = "Shared across environments by design (reviewed)."
  }
  allow {
    unit   = "group/comp10/instances/comp10"
    key    = "k0.k1.setting_10"
    envs   = ["dev", "test", "stage", "prod"]
    reason = "Shared across environments by design (reviewed)."
  }
  allow {
    unit   = "group/comp11/instances/comp11"
    key    = "setting_11"
    envs   = ["dev", "test", "stage", "prod"]
    reason = "Shared across environments by design (reviewed)."
  }
  allow {
    unit   = "group/comp12/instances/comp12"
    key    = "setting_12"
    envs   = ["dev", "test", "stage", "prod"]
    reason = "Shared across environments by design (reviewed)."
  }
  allow {
    unit   = "group/comp13/instances/comp13"
    key    = "setting_13"
    envs   = ["dev", "test", "stage", "prod"]
    reason = "Shared across environments by design (reviewed)."
  }
  allow {
    unit   = "group/comp14/instances/comp14"
    key    = "setting_14"
    envs   = ["dev", "test", "stage", "prod"]
    reason = "Shared across environments by design (reviewed)."
  }
  allow {
    unit   = "group/comp15/instances/comp15"
    key    = "setting_15"
    envs   = ["dev", "test", "stage", "prod"]
    reason = "Shared across environments by design (reviewed)."
  }
  allow {
    unit   = "group/comp16/instances/comp16"
    key    = "setting_16"
    envs   = ["dev", "test", "stage", "prod"]
    reason = "Shared across environments by design (reviewed)."
  }
  allow {
    unit   = "group/comp17/instances/comp17"
    key    = "setting_17"
    envs   = ["dev", "test", "stage", "prod"]
    reason = "Shared across environments by design (reviewed)."
  }
  allow {
    unit   = "group/comp18/instances/comp18"
    key    = "setting_18"
    envs   = ["dev", "test", "stage", "prod"]
    reason = "Shared across environments by design (reviewed)."
  }
  allow {
    unit   = "group/comp19/instances/comp19"
    key    = "setting_19"
    envs   = ["dev", "prod"]
    reason = "Shared across environments by design (reviewed)."
  }
  allow {
    unit   = "group/comp20/instances/comp20"
    key    = "setting_20"
    envs   = ["dev", "test", "stage"]
    reason = "Shared across environments by design (reviewed)."
  }
  allow {
    unit   = "group/comp21/instances/comp21"
    key    = "setting_21"
    envs   = ["prod"]
    reason = "Shared across environments by design (reviewed)."
  }
  allow {
    unit   = "group/comp22/instances/comp22"
    key    = "k0.setting_22"
    envs   = ["prod"]
    reason = "Shared across environments by design (reviewed)."
  }
  allow {
    unit   = "group/comp23/instances/comp23"
    key    = "k0.setting_23"
    envs   = ["dev", "test", "stage", "prod"]
    reason = "Shared across environments by design (reviewed)."
  }
  allow {
    unit   = "group/comp24/instances/comp24"
    key    = "k0.setting_24"
    envs   = ["dev", "test", "stage", "prod"]
    reason = "Shared across environments by design (reviewed)."
  }
  allow {
    unit   = "group/comp25/instances/comp25"
    key    = "k0.k1.setting_25"
    envs   = ["dev", "test", "stage", "prod"]
    reason = "Shared across environments by design (reviewed)."
  }
  allow {
    unit   = "group/comp26/instances/comp26"
    key    = "k0.setting_26"
    envs   = ["dev", "test", "stage", "prod"]
    reason = "Shared across environments by design (reviewed)."
  }
  allow {
    unit   = "group/comp27/instances/comp27"
    key    = "setting_27"
    envs   = ["dev", "test", "stage"]
    reason = "Shared across environments by design (reviewed)."
  }
  allow {
    unit   = "group/comp28/instances/comp28"
    key    = "setting_28"
    envs   = ["dev", "test"]
    reason = "Shared across environments by design (reviewed)."
  }
  allow {
    unit   = "group/comp29/instances/comp29"
    key    = "setting_29"
    envs   = ["dev", "test", "stage"]
    reason = "Shared across environments by design (reviewed)."
  }
  allow {
    unit   = "group/comp30/instances/comp30"
    key    = "setting_30"
    envs   = ["dev", "test", "stage", "prod"]
    reason = "Shared across environments by design (reviewed)."
  }
  allow {
    unit   = "group/comp31/instances/comp31"
    key    = "setting_31"
    envs   = ["dev", "test", "stage", "prod"]
    reason = "Shared across environments by design (reviewed)."
  }
  allow {
    unit   = "group/comp32/instances/comp32"
    key    = "setting_32"
    envs   = ["dev", "test", "stage", "prod"]
    reason = "Shared across environments by design (reviewed)."
  }
  allow {
    unit   = "group/comp33/instances/comp33"
    key    = "setting_33"
    envs   = ["test", "stage", "prod"]
    reason = "Shared across environments by design (reviewed)."
  }
  allow {
    unit   = "group/comp34/instances/comp34"
    key    = "setting_34"
    envs   = ["dev", "prod"]
    reason = "Shared across environments by design (reviewed)."
  }
  allow {
    unit   = "group/comp35/instances/comp35"
    key    = "setting_35"
    envs   = ["dev", "prod"]
    reason = "Shared across environments by design (reviewed)."
  }
  allow {
    unit   = "group/comp36/instances/comp36"
    key    = "setting_36"
    envs   = ["dev", "prod"]
    reason = "Shared across environments by design (reviewed)."
  }
  allow {
    unit   = "group/comp37/instances/comp37"
    key    = "setting_37"
    envs   = ["dev", "prod"]
    reason = "Shared across environments by design (reviewed)."
  }
  allow {
    unit   = "group/comp38/instances/comp38"
    key    = "setting_38"
    envs   = ["dev", "prod"]
    reason = "Shared across environments by design (reviewed)."
  }
  allow {
    unit   = "group/comp39/instances/comp39"
    key    = "setting_39"
    envs   = ["dev", "prod"]
    reason = "Shared across environments by design (reviewed)."
  }
  allow {
    unit   = "group/comp40/instances/comp40"
    key    = "setting_40"
    envs   = ["dev", "prod"]
    reason = "Shared across environments by design (reviewed)."
  }
  allow {
    unit   = "group/comp41/instances/comp41"
    key    = "k0.k1.setting_41"
    envs   = ["dev", "prod"]
    reason = "Shared across environments by design (reviewed)."
  }
  allow {
    unit   = "group/comp42/instances/comp42"
    key    = "k0.k1.setting_42"
    envs   = ["dev", "prod"]
    reason = "Shared across environments by design (reviewed)."
  }
  allow {
    unit   = "group/comp43/instances/comp43"
    key    = "k0.k1.setting_43"
    envs   = ["dev", "prod"]
    reason = "Shared across environments by design (reviewed)."
  }
  allow {
    unit   = "group/comp44/instances/comp44"
    key    = "setting_44"
    envs   = ["dev", "test", "stage", "prod"]
    reason = "Shared across environments by design (reviewed)."
  }
  allow {
    unit   = "group/comp45/instances/comp45"
    key    = "setting_45"
    envs   = ["dev", "test", "stage", "prod"]
    reason = "Shared across environments by design (reviewed)."
  }
  allow {
    unit   = "group/comp46/instances/comp46"
    key    = "setting_46"
    envs   = ["dev", "test", "stage", "prod"]
    reason = "Shared across environments by design (reviewed)."
  }
}
