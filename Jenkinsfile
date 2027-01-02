pipeline {
  agent any
  options { timestamps() }

  stages {
    stage('Frontend checks') {
      steps {
        sh 'npm ci'
        sh 'npm run lint'
        sh 'npm run build'
      }
    }

    stage('Backend check') {
      steps {
        dir('backend') {
          sh 'npm ci'
          sh 'node --check server.js'
        }
      }
    }

    stage('Terraform validation') {
      steps {
        sh 'terraform -chdir=infra/terraform fmt -check -recursive'
        sh 'terraform -chdir=infra/terraform init -backend=false'
        sh 'terraform -chdir=infra/terraform validate'
      }
    }

    stage('Build and scan images') {
      steps {
        sh 'docker build --pull --build-arg VITE_API_BASE_URL=http://localhost:5002 -t jobora-frontend:ci .'
        sh 'docker build --pull -t jobora-backend:ci ./backend'
        sh 'trivy image --exit-code 1 --severity HIGH,CRITICAL jobora-frontend:ci'
        sh 'trivy image --exit-code 1 --severity HIGH,CRITICAL jobora-backend:ci'
      }
    }
  }
}