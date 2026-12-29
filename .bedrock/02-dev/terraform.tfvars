########################################
# Shared Contract Addresses
########################################
# Note: ethereum_rpc_url is defined in secret.auto.tfvars (contains API key)
# Oracle relay / subgraph monitoring: DEV targets Base Sepolia.
# Spot indexer stays on Arbitrum Sepolia — use spot_indexer_contracts + spot_eth_rpc_url (secret).
wallets = {
  clone_factory_address   = "0x998135c509b64083cd27ed976c1bcda35ab7a40b"
  hashrate_oracle_address = "0xf97a1bbfb5e061ef73dad8ebf25939d93639fb7f" # Legacy — superseded by hashprice_btc_address
  futures_address         = "0x56d8d4a03a0f34b93b86e0b7941aff29178d0479"
  multicall_address       = "0xcA11bde05977b3631167028862bE2a173976CA11"
  btcusd_oracle_address   = "0x614dcafa33af0705c7b4a37667ef511f400f36d0" # update 2/6/2026 "0x8d71cD231c2C9b1C85cfa8Cc2b5d0e89974480ea" # DEV ONLY 
  hashprice_btc_address   = "0x6575e5b952822a3df09619763005371d0b95a7d6" # config/dev.env HASHPRICE_BTC_ADDRESS
}

# Spot marketplace / proxy-indexer (Arbitrum Sepolia) — must match spot-marketplace .bedrock/02-dev
spot_indexer_contracts = {
  clone_factory_address   = "0x998135c509b64083cd27ed976c1bcda35ab7a40b"
  hashrate_oracle_address = "0x6f736186d2c93913721e2570c283dff2a08575e9"
}

gs_subgraphs = {
  futures     = "https://api.goldsky.com/api/public/project_cmmz59uoa7b5201wthnkxbuqy/subgraphs/hpow-futures/dev-latest/gn"
  oracles     = "https://api.goldsky.com/api/public/project_cmmz59uoa7b5201wthnkxbuqy/subgraphs/hpow-oracles/dev-latest/gn"
  derivatives = "https://api.goldsky.com/api/public/project_cmmz59uoa7b5201wthnkxbuqy/subgraphs/hpow-derivatives/dev-latest/gn"
}

core_resources = {
  create = true
}

ecs_cluster = {
  create  = true
  protect = false
}

spot_indexer = {
  create          = false
  protect         = false
  task_worker_qty = 1
  task_cpu        = 256
  task_ram        = 512
  ghcr_imagetag   = "latest-dev"
  friendly_name   = "indexer"
}

oracle_relay = {
  create   = true
  task_cpu = 256
  task_ram = 512
}

########################################
# Monitoring Configuration
########################################
monitoring = {
  create                         = true
  create_alarms                  = true
  create_dashboards              = true
  create_metric_filters          = true
  create_subgraph_health_monitor = true
  create_oracle_staleness_check  = true
  notifications_enabled          = true # Set true to enable SNS alerts (disabled to reduce noise in dev)
  dev_alerts_topic_name          = "titanio-dev-hpdx-alerts"
  devops_alerts_topic_name       = "titanio-dev-hpdx-alerts" # Same as dev-alerts in non-prod (all to Slack)
  dashboard_period               = 300
}

# HPDX health dashboard. Exchange is dev.hashpower.exchange. Site is dev.hashpower.io.
hpdx_dashboard = {
  exchange_distribution_id = "E2RPZZWOE5X449"
  site_distribution_id     = "E173TAEULM0X0K"
}

# DEV environment 
monitoring_schedule = {
  subgraph_health_rate_minutes   = 5  # how often to run the lambda to check subgraph health
  oracle_staleness_rate_minutes  = 5  # how often to run the lambda to check oracle staleness
  unhealthy_alarm_period_minutes = 60 # how long to wait before triggering an unhealthy alarm
}

# DEV environment - relaxed thresholds (account for lower check frequency)
alarm_thresholds = {
  ecs_cpu_threshold              = 90
  ecs_memory_threshold           = 90
  ecs_min_running_tasks          = 1
  alb_5xx_threshold              = 20
  alb_unhealthy_threshold        = 1
  alb_latency_threshold          = 15
  rds_cpu_threshold              = 90
  rds_storage_threshold          = 5
  rds_connections_threshold      = 190
  graph_sync_lag_threshold       = 200
  graph_error_threshold          = 20
  oracle_stale_threshold_minutes = 30 # Subgraph data age and lag window
  oracle_warn_age_minutes        = 60  # Slack warning
  oracle_page_age_minutes        = 90  # Page, 30 minutes before the freeze
  oracle_max_age_minutes         = 120 # Venues and margin engine reject older prices (MAX_ORACLE_STALENESS); critical page
  oracle_blocks_behind_threshold = 2  # Page when the relay trails the Bitcoin tip by this many blocks
}

########################################
# Account metadata
########################################
provider_profile     = "titanio-dev"  # Local account profile ... should match account_shortname..kept separate for future ci/cd
account_shortname    = "titanio-dev"  # shortname account code 7 digit + 3 digit eg: titanio-mst, titanio-inf, or rhodium-prd
account_number       = "434960487817" # 12 digit account number 
account_lifecycle    = "dev"          # [sbx, dev, stg, prd] -used for NACL and other reference
default_region       = "us-east-1"
region_shortname     = "use1"
vpc_index            = 1
devops_keypair       = "bedrock-titanio-dev-use1"
titanio_net_edge_vpn = "172.18.16.0/20"
protect_environment  = false
ecs_task_role_arn    = "arn:aws:iam::434960487817:role/ecsTaskExecutionRole" # "arn:aws:iam::330280307271:role/services/bedrock-cicd-lmntkndstui" #

# Default tag values common across all resources in this account.
# Values can be overridden when configuring a resource or module.
default_tags = {
  ServiceOffering = "Cloud Foundation"
  Department      = "DevOps"
  Environment     = "dev"
  Owner           = "aws-titanio-dev@titan.io" #AWS Account Email Address 092029861612 | aws-sandbox@titan.io | OrganizationAccountAccessRole 
  Scope           = "Global"
  CostCenter      = null
  Compliance      = null
  Classification  = null
  Repository      = "https://github.com/hashpower-io/hashprice-oracle.git//.bedrock/02-dev"
  ManagedBy       = "Terraform"
}

# Default Tags for Cloud Foundation resources
foundation_tags = {
  Name          = null
  Capability    = null
  Application   = "Lumerin Hashprice Oracle - DEV"
  LifecycleDate = null
}