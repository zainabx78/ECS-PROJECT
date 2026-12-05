

# Creating the ECR repo as part of the bootstrap folder so the CICD pipeline can use it before running terraform apply for the main infra.

# Private ECR repository for the docker image
resource "aws_ecr_repository" "my-ecr-repo" {
  name         = "razzia-app"
  force_delete = true # lets terraform destroy delete it even with an image inside
  image_tag_mutability = "IMMUTABLE"
}

# This lifecycle policy:
# - Only keeps tagged (non tagged get deleted) and the newest 20 tagged images.
resource "aws_ecr_lifecycle_policy" "my_app" {
  repository = aws_ecr_repository.my-ecr-repo.name

  policy = jsonencode({
    rules = [
      {
        rulePriority = 1
        description  = "Delete untagged images after 7 days"
        selection = {
          tagStatus   = "untagged"
          countType   = "sinceImagePushed"
          countUnit   = "days"
          countNumber = 7
        }
        action = { type = "expire" }
      },
      {
        rulePriority = 2
        description  = "Keep only the 20 newest images"
        selection = {
          tagStatus   = "any"
          countType   = "imageCountMoreThan"
          countNumber = 20
        }
        action = { type = "expire" }
      }
    ]
  })
}