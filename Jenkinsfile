pipeline {
  agent any
  options { timestamps() }
  triggers { pollSCM('H/1 * * * *') }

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
        withCredentials([file(credentialsId: 'jobora-frontend-env-production', variable: 'FRONTEND_ENV_FILE')]) {
          sh '''
            DOCKER_BUILDKIT=1 docker build --pull \
              --secret id=frontend-env,src="$FRONTEND_ENV_FILE" \
              --build-arg VITE_API_BASE_URL=http://localhost:5002 \
              -t jobora-frontend:${BUILD_NUMBER} .
          '''
        }
        sh 'docker build --pull -t jobora-backend:${BUILD_NUMBER} ./backend'
        sh 'trivy image --exit-code 1 --severity HIGH,CRITICAL jobora-frontend:${BUILD_NUMBER}'
        sh 'trivy image --exit-code 1 --severity HIGH,CRITICAL jobora-backend:${BUILD_NUMBER}'
      }
    }

    stage('Deploy to local Kubernetes') {
      steps {
        sh '''
          set -eu
          /opt/homebrew/bin/kind load docker-image \
            jobora-frontend:${BUILD_NUMBER} \
            jobora-backend:${BUILD_NUMBER} \
            --name jobora-dev

          /opt/homebrew/bin/kubectl kustomize k8s \
            | sed \
              -e "s|jobora-frontend:dev|jobora-frontend:${BUILD_NUMBER}|g" \
              -e "s|jobora-backend:dev|jobora-backend:${BUILD_NUMBER}|g" \
            | /opt/homebrew/bin/kubectl --context=kind-jobora-dev apply -f -

          /opt/homebrew/bin/kubectl --context=kind-jobora-dev rollout status deployment/backend \
            --namespace=jobora --timeout=360s
          /opt/homebrew/bin/kubectl --context=kind-jobora-dev rollout status deployment/frontend \
            --namespace=jobora --timeout=360s
        '''
      }
    }
  }
}