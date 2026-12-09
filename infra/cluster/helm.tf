resource "helm_release" "traefik" {
  name             = "traefik"
  repository       = "https://traefik.github.io/charts"
  chart            = "traefik"
  version          = "39.0.8"
  namespace        = "traefik"
  create_namespace = true

  values = [yamlencode({
    service = {
      annotations = {
        "service.beta.kubernetes.io/aws-load-balancer-type" = "nlb"
      }
    }
    ports = {
      web = {
        http = {
          redirections = {
            entryPoint = {
              to        = "websecure"
              scheme    = "https"
              permanent = true
            }
          }
        }
      }
    }
  })]
}

resource "helm_release" "cert_manager" {
  name             = "cert-manager"
  repository       = "oci://quay.io/jetstack/charts"
  chart            = "cert-manager"
  namespace        = "cert-manager"
  create_namespace = true
  version          = "v1.21.3"

  values = [yamlencode({
    serviceAccount = {
      annotations = {
        "eks.amazonaws.com/role-arn" = module.cert_manager_irsa.role_arn
      }
    }
    # Check DNS-01 records with public resolvers, not the VPC resolver's cached delegation
    dns01RecursiveNameservers     = "1.1.1.1:53,8.8.8.8:53"
    dns01RecursiveNameserversOnly = true
  })]

  set = [{
    name  = "crds.enabled"
    value = "true"
  }]
}

resource "helm_release" "external_dns" {
  name             = "external-dns"
  repository       = "https://kubernetes-sigs.github.io/external-dns"
  chart            = "external-dns"
  namespace        = "external-dns"
  create_namespace = true
  version          = "1.21.1"

  values = [yamlencode({
    serviceAccount = {
      annotations = {
        "eks.amazonaws.com/role-arn" = module.external_dns_irsa.role_arn
      }
    }
    txtOwnerId    = module.eks.cluster_name
    domainFilters = ["mustafawarsame.com"]
  })]
}


resource "helm_release" "argo_cd" {
  name             = "argocd"
  repository       = "https://argoproj.github.io/argo-helm"
  chart            = "argo-cd"
  version          = "10.18.0"
  namespace        = "argocd"
  create_namespace = true
}

resource "helm_release" "prometheus" {
  name             = "prometheus"
  repository       = "oci://ghcr.io/prometheus-community/charts"
  chart            = "kube-prometheus-stack"
  version          = "94.4.0"
  namespace        = "prometheus"
  create_namespace = true
}

