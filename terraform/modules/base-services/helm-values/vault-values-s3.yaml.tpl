global:
  enabled: true

server:
  image:
    repository: hashicorp/vault
    tag: "1.15.2"
  
  replicas: 1
  
  resources:
    requests:
      cpu: 250m
      memory: 256Mi
    limits:
      cpu: 500m
      memory: 512Mi
  
  # Disable PVC storage - using S3 instead
  dataStorage:
    enabled: false
  
  # Use custom service account with IAM role
  serviceAccount:
    create: false
    name: vault
  
  standalone:
    enabled: true
    config: |
      ui = true
      
      listener "tcp" {
        tls_disable = 1
        address = "[::]:8200"
        cluster_address = "[::]:8201"
      }
      
      storage "s3" {
        bucket    = "${vault_s3_bucket}"
        region    = "${vault_s3_region}"
        kms_key_id = "${vault_kms_key_id}"
        path      = "vault-data"
      }
      
      seal "awskms" {
        region     = "${vault_s3_region}"
        kms_key_id = "${vault_kms_key_id}"
      }

ui:
  enabled: true
  serviceType: ClusterIP
  serviceNodePort: null

csi:
  enabled: false

injector:
  enabled: true
  resources:
    requests:
      cpu: 100m
      memory: 128Mi
    limits:
      cpu: 200m
      memory: 256Mi

