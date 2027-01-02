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
        sh 'docker build --pull --build-arg VITE_API_BASE_URL=http://localhost:5002 -t jobora-frontend:${BUILD_NUMBER} .'
        sh 'docker build --pull -t jobora-backend:${BUILD_NUMBER} ./backend'
        sh 'trivy image --exit-code 1 --severity HIGH,CRITICAL jobora-frontend:${BUILD_NUMBER}'
        sh 'trivy image --exit-code 1 --severity HIGH,CRITICAL jobora-backend:${BUILD_NUMBER}'
      }
    }

    stage('Deploy to local Kubernetes') {
      environment {
        PATH+HOMEBREW = '/opt/homebrew/bin'
      }
      steps {
        sh '''
          set -eu
          kind load docker-image \
            jobora-frontend:${BUILD_NUMBER} \
            jobora-backend:${BUILD_NUMBER} \
            --name jobora-dev

          kubectl kustomize k8s \
            | sed \
              -e "s|jobora-frontend:dev|jobora-frontend:${BUILD_NUMBER}|g" \
              -e "s|jobora-backend:dev|jobora-backend:${BUILD_NUMBER}|g" \
            | kubectl --context=kind-jobora-dev apply -f -

          kubectl --context=kind-jobora-dev rollout status deployment/backend \
            --namespace=jobora --timeout=360s
          kubectl --context=kind-jobora-dev rollout status deployment/frontend \
            --namespace=jobora --timeout=360s
        '''
      }
    }
  }
}