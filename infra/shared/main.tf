module "ecr" {
  source    = "../modules/ecr"
  ecr_repos = ["yolov8n-frontend", "yolov8n-backend"]
}
