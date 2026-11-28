# Values printed after apply (and by "terraform output").

output "app_public_ip" {
  description = "Public IP of the app instance. Clients call http://<this>:8000."
  value       = aws_instance.app.public_ip
}

output "gpu_private_ip" {
  description = "Private IP of the GPU instance. The API reaches vLLM at http://<this>:8000."
  value       = aws_instance.gpu.private_ip
}

output "app_instance_id" {
  description = "App instance ID, the target for SSM sessions and Run Command deploys."
  value       = aws_instance.app.id
}

output "gpu_instance_id" {
  description = "GPU instance ID, the target for SSM sessions and Run Command deploys."
  value       = aws_instance.gpu.id
}
