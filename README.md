# Documentation CI/CD Générique — Apps générées par IA sur GitLab

**Objectif :** Intégrer une application générée par une IA (Emergent, v0, Bolt, Lovable, Cursor, ChatGPT, Claude, etc.) dans un pipeline CI/CD GitLab self-hosted, peu importe le stack technique.

**Infrastructure cible :** GitLab CE + GitLab Runner + Docker
**Environnement type :** Serveur Linux (Debian/Ubuntu) — IP exemple : `192.168.10.18`
**Date :** Avril 2026

---

## Table des matières

1. [Philosophie et architecture générique](#1-philosophie-et-architecture-générique)
2. [Infrastructure commune (GitLab + Runner)](#2-infrastructure-commune-gitlab--runner)
3. [Workflow : du code IA au déploiement](#3-workflow--du-code-ia-au-déploiement)
4. [Pipeline CI/CD universel (template)](#4-pipeline-cicd-universel-template)
5. [Stack 1 — MERN (MongoDB + Express + React + Node)](#5-stack-1--mern-mongodb--express--react--node)
6. [Stack 2 — React + Django + PostgreSQL](#6-stack-2--react--django--postgresql)
7. [Stack 3 — React + FastAPI + MongoDB](#7-stack-3--react--fastapi--mongodb)
8. [Stack 4 — Next.js full-stack](#8-stack-4--nextjs-full-stack)
9. [Stack 5 — Vue + Laravel + MySQL](#9-stack-5--vue--laravel--mysql)
10. [Stack 6 — SvelteKit + Supabase](#10-stack-6--sveltekit--supabase)
11. [Gestion des secrets et variables d'environnement](#11-gestion-des-secrets-et-variables-denvironnement)
12. [Problèmes universels et solutions](#12-problèmes-universels-et-solutions)
13. [Checklist d'intégration IA → CI/CD](#13-checklist-dintégration-ia--cicd)

---

## 1. Philosophie et architecture générique

### 1.1 Principe directeur

Quel que soit le stack, **le pipeline CI/CD reste fondamentalement le même** :

```
git push → GitLab → Runner → TEST → BUILD → DEPLOY → App live
```

Ce qui change selon le stack, c'est :
- Le **Dockerfile** (image de base, commandes d'install/build)
- Le **docker-compose.yml** (services dépendants : DB, cache, etc.)
- Les **commandes de test** (`npm test`, `pytest`, `php artisan test`...)
- Les **variables d'environnement** (DB connection strings, API keys...)

### 1.2 Architecture cible

```
┌─────────────────────────────────────────────────────────────────┐
│                    Serveur Linux (auto-hébergé)                 │
│                                                                 │
│  ┌──────────────────┐    ┌──────────────────┐                   │
│  │   GitLab CE      │◄───│  GitLab Runner   │                   │
│  │  :8080           │    │  (docker exec)   │                   │
│  └──────────────────┘    └────────┬─────────┘                   │
│                                   │                             │
│                          /var/run/docker.sock                   │
│                                   │                             │
│              ┌────────────────────┼────────────────────┐        │
│              │                    │                    │        │
│      ┌───────▼──────┐    ┌────────▼──────┐    ┌───────▼─────┐   │
│      │  Frontend    │    │   Backend     │    │  Database   │   │
│      │  (React,     │◄──►│  (Django,     │◄──►│  (Postgres, │   │
│      │   Next, Vue) │    │   FastAPI...) │    │   Mongo...) │   │
│      └──────────────┘    └───────────────┘    └─────────────┘   │
└─────────────────────────────────────────────────────────────────┘
```

### 1.3 Pourquoi cette architecture est agnostique au stack

Tous les stacks modernes peuvent être conteneurisés. La conteneurisation **abstrait** les différences entre Node, Python, PHP, Go, Ruby, etc. : le runner exécute toujours `docker build` et `docker compose up`, peu importe ce qui se passe à l'intérieur.

---

## 2. Infrastructure commune (GitLab + Runner)

> Cette section est **identique pour tous les stacks**. À configurer une seule fois.

### 2.1 Déploiement de GitLab CE

Créer le répertoire `/home/administrator/gitlab/` et y placer :

**Fichier `.env` :**

```env
GITLAB_HOME=/home/administrator/gitlab
GITLAB_HOSTNAME=192.168.10.18
GITLAB_HTTP_PORT=8080
GITLAB_HTTPS_PORT=8443
GITLAB_SSH_PORT=2222
```

**Fichier `docker-compose.yml` :**

```yaml
services:
  gitlab:
    image: gitlab/gitlab-ce:latest
    container_name: gitlab
    restart: unless-stopped
    hostname: '${GITLAB_HOSTNAME}'
    environment:
      GITLAB_OMNIBUS_CONFIG: |
        external_url 'http://${GITLAB_HOSTNAME}:${GITLAB_HTTP_PORT}'
        nginx['listen_port'] = 80
        gitlab_rails['gitlab_shell_ssh_port'] = ${GITLAB_SSH_PORT}
        prometheus_monitoring['enable'] = false
        puma['worker_processes'] = 2
        sidekiq['concurrency'] = 10
    ports:
      - '${GITLAB_HTTP_PORT}:80'
      - '${GITLAB_HTTPS_PORT}:443'
      - '${GITLAB_SSH_PORT}:22'
    volumes:
      - '${GITLAB_HOME}/config:/etc/gitlab'
      - '${GITLAB_HOME}/logs:/var/log/gitlab'
      - '${GITLAB_HOME}/data:/var/opt/gitlab'
    shm_size: '256m'
```

**Démarrage :**

```bash
docker compose up -d
# Attendre 3-5 minutes
docker exec gitlab cat /etc/gitlab/initial_root_password
```

### 2.2 Déploiement du GitLab Runner

```bash
docker run -d \
  --name gitlab-runner \
  --restart unless-stopped \
  -v /srv/gitlab-runner/config:/etc/gitlab-runner \
  -v /var/run/docker.sock:/var/run/docker.sock \
  gitlab/gitlab-runner:latest
```

> **Point clé universel :** monter `/var/run/docker.sock` permet au runner d'exécuter `docker build` et `docker compose` **sans mode privilégié** (pas besoin de Docker-in-Docker).

### 2.3 Enregistrement du Runner

Récupérer le token dans **GitLab → Project → Settings → CI/CD → Runners**, puis :

```bash
docker exec -it gitlab-runner gitlab-runner register \
  --non-interactive \
  --url "http://192.168.10.18:8080" \
  --registration-token "<TOKEN>" \
  --executor "docker" \
  --docker-image "alpine:latest" \
  --description "docker-runner" \
  --docker-network-mode "host" \
  --docker-volumes "/cache" \
  --docker-volumes "/var/run/docker.sock:/var/run/docker.sock"
```

> L'image par défaut (`alpine:latest`) est volontairement minimale : **chaque job du pipeline spécifie sa propre image** selon le stack.

---

## 3. Workflow : du code IA au déploiement

### 3.1 Étapes typiques après génération par IA

```
┌──────────────┐
│ 1. IA génère │  Emergent / v0 / Bolt / Lovable / Cursor / ChatGPT
│    le code   │
└──────┬───────┘
       │
       ▼
┌──────────────┐
│ 2. Téléchar- │  Export ZIP, git clone, ou copie manuelle
│    gement    │
└──────┬───────┘
       │
       ▼
┌──────────────────┐
│ 3. Vérification  │  Le code tourne-t-il en local ?
│    locale        │  Tests passent-ils ?
└──────┬───────────┘
       │
       ▼
┌──────────────────┐
│ 4. Ajout des     │  Dockerfile + docker-compose.yml
│    fichiers CI   │  + .gitlab-ci.yml + .env.example
└──────┬───────────┘
       │
       ▼
┌──────────────────┐
│ 5. Push GitLab   │  git remote add origin http://192.168.10.18:8080/...
│                  │  git push -u origin main
└──────┬───────────┘
       │
       ▼
┌──────────────────┐
│ 6. Pipeline auto │  Test → Build → Deploy
└──────────────────┘
```

### 3.2 Ce qu'il faut souvent **ajouter** au code IA

Les IA génèrent rarement les fichiers d'infra complets. Voici ce qu'il faut typiquement créer ou compléter :

| Fichier | Présent par défaut ? | Action |
|---------|----------------------|--------|
| `Dockerfile` | Parfois | Vérifier / créer |
| `docker-compose.yml` | Rarement | Créer |
| `.gitlab-ci.yml` | Jamais | Créer |
| `.dockerignore` | Rarement | Créer |
| `.env.example` | Parfois | Compléter |
| `README.md` | Souvent | Adapter |
| Tests | Variable | Vérifier qu'ils passent |

### 3.3 Initialisation du dépôt Git

```bash
cd mon-app-generee-par-ia/
git init
git add .
git commit -m "chore: initial commit from AI generation"

# Sur GitLab : créer un projet vide, puis :
git remote add origin http://192.168.10.18:8080/<user>/<projet>.git
git push -u origin main
```

---

## 4. Pipeline CI/CD universel (template)

### 4.1 Structure générique de `.gitlab-ci.yml`

```yaml
stages:
  - test
  - build
  - deploy

variables:
  IMAGE_NAME: mon-app
  IMAGE_TAG: $CI_COMMIT_SHORT_SHA

# ─── TEST ──────────────────────────────────────────
test:
  stage: test
  image: <IMAGE_DU_LANGAGE>     # ex: node:20, python:3.12, php:8.3
  before_script:
    - <COMMANDES_INSTALL>        # ex: npm ci, pip install -r requirements.txt
  script:
    - <COMMANDES_TEST>           # ex: npm test, pytest, php artisan test

# ─── BUILD ─────────────────────────────────────────
build:
  stage: build
  image: docker:27
  variables:
    DOCKER_HOST: unix:///var/run/docker.sock
  script:
    - docker build -t $IMAGE_NAME:$IMAGE_TAG .
    - docker tag $IMAGE_NAME:$IMAGE_TAG $IMAGE_NAME:latest
  only:
    - main
    - develop

# ─── DEPLOY ────────────────────────────────────────
deploy:
  stage: deploy
  image: docker:27
  variables:
    DOCKER_HOST: unix:///var/run/docker.sock
  script:
    - docker compose down --remove-orphans || true
    - docker compose up -d --build
    - docker compose ps
  environment:
    name: production
    url: http://192.168.10.18:<PORT_APP>
  only:
    - main
```

### 4.2 Les 3 questions à se poser pour adapter ce template

1. **Quelle image Docker pour les tests ?** → Selon le langage du backend (ou du package manager du frontend).
2. **Quelles commandes d'installation et de test ?** → Voir la doc du framework.
3. **Quels services dépendants ?** → DB, cache, queue... à déclarer dans `docker-compose.yml`.

---

## 5. Stack 1 — MERN (MongoDB + Express + React + Node)

### 5.1 Structure typique

```
mern-app/
├── client/              # Frontend React
│   ├── package.json
│   └── src/
├── server/              # Backend Express
│   ├── package.json
│   ├── index.js
│   └── routes/
├── docker-compose.yml
├── Dockerfile.client
├── Dockerfile.server
└── .gitlab-ci.yml
```

### 5.2 `Dockerfile.server` (Express + Node)

```dockerfile
FROM node:20-alpine

WORKDIR /app

COPY server/package*.json ./
RUN npm ci --omit=dev

COPY server/ .

EXPOSE 5000

CMD ["node", "index.js"]
```

### 5.3 `Dockerfile.client` (React, multi-stage)

```dockerfile
# ── Stage 1 : Build ───────────────────────────
FROM node:20-alpine AS builder
WORKDIR /app
COPY client/package*.json ./
RUN npm ci
COPY client/ .
RUN npm run build

# ── Stage 2 : Serve via Nginx ─────────────────
FROM nginx:alpine
COPY --from=builder /app/build /usr/share/nginx/html
COPY client/nginx.conf /etc/nginx/conf.d/default.conf
EXPOSE 80
```

### 5.4 `docker-compose.yml`

```yaml
services:
  mongo:
    image: mongo:7
    container_name: mern-mongo
    restart: unless-stopped
    volumes:
      - mongo_data:/data/db
    environment:
      - MONGO_INITDB_ROOT_USERNAME=admin
      - MONGO_INITDB_ROOT_PASSWORD=changeme

  server:
    build:
      context: .
      dockerfile: Dockerfile.server
    container_name: mern-server
    restart: unless-stopped
    ports:
      - "5000:5000"
    environment:
      - MONGO_URI=mongodb://admin:changeme@mongo:27017/mernapp?authSource=admin
      - JWT_SECRET=${JWT_SECRET}
      - NODE_ENV=production
    depends_on:
      - mongo

  client:
    build:
      context: .
      dockerfile: Dockerfile.client
    container_name: mern-client
    restart: unless-stopped
    ports:
      - "8001:80"
    depends_on:
      - server

volumes:
  mongo_data:
```

### 5.5 `.gitlab-ci.yml` MERN

```yaml
stages:
  - test
  - build
  - deploy

test_server:
  stage: test
  image: node:20-alpine
  before_script:
    - cd server && npm ci
  script:
    - npm test

test_client:
  stage: test
  image: node:20-alpine
  before_script:
    - cd client && npm ci
  script:
    - npm test -- --watchAll=false

build:
  stage: build
  image: docker:27
  variables:
    DOCKER_HOST: unix:///var/run/docker.sock
  script:
    - docker build -f Dockerfile.server -t mern-server:$CI_COMMIT_SHORT_SHA .
    - docker build -f Dockerfile.client -t mern-client:$CI_COMMIT_SHORT_SHA .
  only:
    - main

deploy:
  stage: deploy
  image: docker:27
  variables:
    DOCKER_HOST: unix:///var/run/docker.sock
  script:
    - docker compose down --remove-orphans || true
    - docker compose up -d --build
  only:
    - main
```

---

## 6. Stack 2 — React + Django + PostgreSQL

### 6.1 Structure typique

```
react-django-app/
├── frontend/            # React (Vite ou CRA)
│   ├── package.json
│   └── src/
├── backend/             # Django + DRF
│   ├── manage.py
│   ├── requirements.txt
│   ├── config/
│   └── api/
├── docker-compose.yml
├── frontend/Dockerfile
├── backend/Dockerfile
└── .gitlab-ci.yml
```

### 6.2 `backend/Dockerfile`

```dockerfile
FROM python:3.12-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1

WORKDIR /app

RUN apt-get update && apt-get install -y --no-install-recommends \
    libpq-dev gcc curl && \
    rm -rf /var/lib/apt/lists/*

COPY backend/requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY backend/ .

RUN python manage.py collectstatic --noinput

EXPOSE 8000

CMD ["gunicorn", "config.wsgi:application", "--bind", "0.0.0.0:8000", "--workers", "3"]
```

### 6.3 `frontend/Dockerfile`

```dockerfile
FROM node:20-alpine AS builder
WORKDIR /app
COPY frontend/package*.json ./
RUN npm ci
COPY frontend/ .
RUN npm run build

FROM nginx:alpine
COPY --from=builder /app/dist /usr/share/nginx/html
COPY frontend/nginx.conf /etc/nginx/conf.d/default.conf
EXPOSE 80
```

### 6.4 `docker-compose.yml`

```yaml
services:
  postgres:
    image: postgres:16-alpine
    container_name: rd-postgres
    restart: unless-stopped
    volumes:
      - pg_data:/var/lib/postgresql/data
    environment:
      - POSTGRES_DB=appdb
      - POSTGRES_USER=appuser
      - POSTGRES_PASSWORD=${POSTGRES_PASSWORD}

  backend:
    build:
      context: .
      dockerfile: backend/Dockerfile
    container_name: rd-backend
    restart: unless-stopped
    ports:
      - "8000:8000"
    environment:
      - DATABASE_URL=postgres://appuser:${POSTGRES_PASSWORD}@postgres:5432/appdb
      - DJANGO_SECRET_KEY=${DJANGO_SECRET_KEY}
      - DEBUG=False
      - ALLOWED_HOSTS=*
    depends_on:
      - postgres
    command: >
      sh -c "python manage.py migrate &&
             gunicorn config.wsgi:application --bind 0.0.0.0:8000 --workers 3"

  frontend:
    build:
      context: .
      dockerfile: frontend/Dockerfile
    container_name: rd-frontend
    restart: unless-stopped
    ports:
      - "8002:80"
    depends_on:
      - backend

volumes:
  pg_data:
```

### 6.5 `.gitlab-ci.yml`

```yaml
stages:
  - test
  - build
  - deploy

test_backend:
  stage: test
  image: python:3.12-slim
  services:
    - postgres:16-alpine
  variables:
    POSTGRES_DB: testdb
    POSTGRES_USER: testuser
    POSTGRES_PASSWORD: testpass
    DATABASE_URL: postgres://testuser:testpass@postgres:5432/testdb
  before_script:
    - cd backend
    - pip install -r requirements.txt --quiet
  script:
    - python manage.py migrate
    - python manage.py test

test_frontend:
  stage: test
  image: node:20-alpine
  before_script:
    - cd frontend && npm ci
  script:
    - npm test -- --run

build:
  stage: build
  image: docker:27
  variables:
    DOCKER_HOST: unix:///var/run/docker.sock
  script:
    - docker compose build
  only:
    - main

deploy:
  stage: deploy
  image: docker:27
  variables:
    DOCKER_HOST: unix:///var/run/docker.sock
  script:
    - docker compose down --remove-orphans || true
    - docker compose up -d --build
  only:
    - main
```

---

## 7. Stack 3 — React + FastAPI + MongoDB

### 7.1 Structure typique

```
react-fastapi-app/
├── frontend/            # React
├── backend/             # FastAPI
│   ├── main.py
│   ├── requirements.txt
│   ├── routers/
│   └── models/
├── docker-compose.yml
├── frontend/Dockerfile
├── backend/Dockerfile
└── .gitlab-ci.yml
```

### 7.2 `backend/Dockerfile`

```dockerfile
FROM python:3.12-slim

WORKDIR /app

RUN apt-get update && apt-get install -y --no-install-recommends curl \
    && rm -rf /var/lib/apt/lists/*

COPY backend/requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY backend/ .

EXPOSE 8000

CMD ["uvicorn", "main:app", "--host", "0.0.0.0", "--port", "8000", "--workers", "2"]
```

### 7.3 `backend/requirements.txt` (exemple)

```
fastapi==0.115.0
uvicorn[standard]==0.30.0
motor==3.5.0
pydantic==2.8.0
python-jose[cryptography]==3.3.0
passlib[bcrypt]==1.7.4
pytest==8.3.0
pytest-asyncio==0.24.0
httpx==0.27.0
```

### 7.4 `docker-compose.yml`

```yaml
services:
  mongo:
    image: mongo:7
    container_name: rf-mongo
    restart: unless-stopped
    volumes:
      - mongo_data:/data/db
    environment:
      - MONGO_INITDB_ROOT_USERNAME=admin
      - MONGO_INITDB_ROOT_PASSWORD=${MONGO_PASSWORD}

  backend:
    build:
      context: .
      dockerfile: backend/Dockerfile
    container_name: rf-backend
    restart: unless-stopped
    ports:
      - "8000:8000"
    environment:
      - MONGO_URI=mongodb://admin:${MONGO_PASSWORD}@mongo:27017/?authSource=admin
      - JWT_SECRET=${JWT_SECRET}
    depends_on:
      - mongo

  frontend:
    build:
      context: .
      dockerfile: frontend/Dockerfile
    container_name: rf-frontend
    restart: unless-stopped
    ports:
      - "8003:80"
    depends_on:
      - backend

volumes:
  mongo_data:
```

### 7.5 `.gitlab-ci.yml`

```yaml
stages:
  - test
  - build
  - deploy

test_backend:
  stage: test
  image: python:3.12-slim
  services:
    - mongo:7
  variables:
    MONGO_URI: mongodb://mongo:27017/testdb
  before_script:
    - cd backend && pip install -r requirements.txt --quiet
  script:
    - pytest -v

test_frontend:
  stage: test
  image: node:20-alpine
  before_script:
    - cd frontend && npm ci
  script:
    - npm test -- --run

build:
  stage: build
  image: docker:27
  variables:
    DOCKER_HOST: unix:///var/run/docker.sock
  script:
    - docker compose build
  only:
    - main

deploy:
  stage: deploy
  image: docker:27
  variables:
    DOCKER_HOST: unix:///var/run/docker.sock
  script:
    - docker compose down --remove-orphans || true
    - docker compose up -d --build
  only:
    - main
```

> **Note Emergent :** les apps générées par Emergent.sh utilisent fréquemment ce stack (FastAPI + Mongo + React). Ce template est directement applicable à un export Emergent.

---

## 8. Stack 4 — Next.js full-stack

Next.js permet de gérer frontend + API routes dans un seul projet, ce qui simplifie le déploiement.

### 8.1 Structure typique

```
nextjs-app/
├── package.json
├── next.config.js
├── app/                 # App router (Next 13+)
│   ├── api/             # Routes API
│   └── page.tsx
├── prisma/              # ORM (optionnel)
│   └── schema.prisma
├── Dockerfile
├── docker-compose.yml
└── .gitlab-ci.yml
```

### 8.2 `Dockerfile` (multi-stage optimisé)

```dockerfile
# ── Stage 1 : Dependencies ────────────────────
FROM node:20-alpine AS deps
WORKDIR /app
COPY package*.json ./
RUN npm ci

# ── Stage 2 : Build ───────────────────────────
FROM node:20-alpine AS builder
WORKDIR /app
COPY --from=deps /app/node_modules ./node_modules
COPY . .
RUN npm run build

# ── Stage 3 : Runtime ─────────────────────────
FROM node:20-alpine AS runner
WORKDIR /app

ENV NODE_ENV=production

COPY --from=builder /app/public ./public
COPY --from=builder /app/.next/standalone ./
COPY --from=builder /app/.next/static ./.next/static

EXPOSE 3000

CMD ["node", "server.js"]
```

> Pour que le mode `standalone` fonctionne, ajouter dans `next.config.js` :
> ```js
> module.exports = { output: 'standalone' }
> ```

### 8.3 `docker-compose.yml`

```yaml
services:
  postgres:
    image: postgres:16-alpine
    container_name: next-postgres
    restart: unless-stopped
    volumes:
      - pg_data:/var/lib/postgresql/data
    environment:
      - POSTGRES_DB=nextapp
      - POSTGRES_USER=next
      - POSTGRES_PASSWORD=${POSTGRES_PASSWORD}

  app:
    build: .
    container_name: nextjs-app
    restart: unless-stopped
    ports:
      - "3000:3000"
    environment:
      - DATABASE_URL=postgres://next:${POSTGRES_PASSWORD}@postgres:5432/nextapp
      - NEXTAUTH_SECRET=${NEXTAUTH_SECRET}
      - NEXTAUTH_URL=http://192.168.10.18:3000
    depends_on:
      - postgres

volumes:
  pg_data:
```

### 8.4 `.gitlab-ci.yml`

```yaml
stages:
  - test
  - build
  - deploy

test:
  stage: test
  image: node:20-alpine
  before_script:
    - npm ci
  script:
    - npm run lint
    - npm test -- --run

build:
  stage: build
  image: docker:27
  variables:
    DOCKER_HOST: unix:///var/run/docker.sock
  script:
    - docker build -t nextjs-app:$CI_COMMIT_SHORT_SHA .
    - docker tag nextjs-app:$CI_COMMIT_SHORT_SHA nextjs-app:latest
  only:
    - main

deploy:
  stage: deploy
  image: docker:27
  variables:
    DOCKER_HOST: unix:///var/run/docker.sock
  script:
    - docker compose down --remove-orphans || true
    - docker compose up -d --build
    - docker compose exec -T app npx prisma migrate deploy || true
  only:
    - main
```

> **Note v0 / Bolt / Lovable :** ces outils génèrent souvent du Next.js. Ce template est directement réutilisable.

---

## 9. Stack 5 — Vue + Laravel + MySQL

### 9.1 Structure typique

```
vue-laravel-app/
├── frontend/            # Vue 3 (Vite)
├── backend/             # Laravel 11
│   ├── artisan
│   ├── composer.json
│   ├── app/
│   └── routes/api.php
├── docker-compose.yml
└── .gitlab-ci.yml
```

### 9.2 `backend/Dockerfile`

```dockerfile
FROM php:8.3-fpm-alpine

RUN apk add --no-cache \
    nginx \
    supervisor \
    git \
    unzip \
    libpng-dev \
    libzip-dev \
    icu-dev

RUN docker-php-ext-install pdo_mysql gd zip intl bcmath

COPY --from=composer:2 /usr/bin/composer /usr/bin/composer

WORKDIR /var/www/html

COPY backend/composer*.json ./
RUN composer install --no-dev --no-scripts --no-autoloader --prefer-dist

COPY backend/ .
RUN composer dump-autoload --optimize

RUN chown -R www-data:www-data storage bootstrap/cache

COPY backend/docker/nginx.conf /etc/nginx/nginx.conf
COPY backend/docker/supervisord.conf /etc/supervisord.conf

EXPOSE 80

CMD ["supervisord", "-c", "/etc/supervisord.conf"]
```

### 9.3 `docker-compose.yml`

```yaml
services:
  mysql:
    image: mysql:8.0
    container_name: vl-mysql
    restart: unless-stopped
    volumes:
      - mysql_data:/var/lib/mysql
    environment:
      - MYSQL_DATABASE=laravel
      - MYSQL_USER=laravel
      - MYSQL_PASSWORD=${MYSQL_PASSWORD}
      - MYSQL_ROOT_PASSWORD=${MYSQL_ROOT_PASSWORD}

  backend:
    build:
      context: .
      dockerfile: backend/Dockerfile
    container_name: vl-backend
    restart: unless-stopped
    ports:
      - "8004:80"
    environment:
      - APP_KEY=${APP_KEY}
      - APP_ENV=production
      - DB_HOST=mysql
      - DB_DATABASE=laravel
      - DB_USERNAME=laravel
      - DB_PASSWORD=${MYSQL_PASSWORD}
    depends_on:
      - mysql

  frontend:
    build:
      context: .
      dockerfile: frontend/Dockerfile
    container_name: vl-frontend
    restart: unless-stopped
    ports:
      - "8005:80"
    depends_on:
      - backend

volumes:
  mysql_data:
```

### 9.4 `.gitlab-ci.yml`

```yaml
stages:
  - test
  - build
  - deploy

test_backend:
  stage: test
  image: php:8.3-cli-alpine
  services:
    - mysql:8.0
  variables:
    MYSQL_DATABASE: testing
    MYSQL_ROOT_PASSWORD: root
    DB_HOST: mysql
    DB_DATABASE: testing
    DB_USERNAME: root
    DB_PASSWORD: root
  before_script:
    - apk add --no-cache git unzip
    - curl -sS https://getcomposer.org/installer | php -- --install-dir=/usr/local/bin --filename=composer
    - cd backend && composer install --prefer-dist --no-progress
    - cp .env.example .env && php artisan key:generate
  script:
    - php artisan migrate --force
    - php artisan test

test_frontend:
  stage: test
  image: node:20-alpine
  before_script:
    - cd frontend && npm ci
  script:
    - npm run test:unit -- --run

build:
  stage: build
  image: docker:27
  variables:
    DOCKER_HOST: unix:///var/run/docker.sock
  script:
    - docker compose build
  only:
    - main

deploy:
  stage: deploy
  image: docker:27
  variables:
    DOCKER_HOST: unix:///var/run/docker.sock
  script:
    - docker compose down --remove-orphans || true
    - docker compose up -d --build
    - docker compose exec -T backend php artisan migrate --force
  only:
    - main
```

---

## 10. Stack 6 — SvelteKit + Supabase

Cas particulier : la base de données est hébergée chez **Supabase** (cloud), donc seul le frontend SvelteKit est déployé.

### 10.1 `Dockerfile`

```dockerfile
FROM node:20-alpine AS builder
WORKDIR /app
COPY package*.json ./
RUN npm ci
COPY . .
RUN npm run build

FROM node:20-alpine
WORKDIR /app
COPY --from=builder /app/build ./build
COPY --from=builder /app/node_modules ./node_modules
COPY package.json .
ENV NODE_ENV=production
EXPOSE 3000
CMD ["node", "build"]
```

### 10.2 `docker-compose.yml`

```yaml
services:
  app:
    build: .
    container_name: sveltekit-app
    restart: unless-stopped
    ports:
      - "3000:3000"
    environment:
      - PUBLIC_SUPABASE_URL=${PUBLIC_SUPABASE_URL}
      - PUBLIC_SUPABASE_ANON_KEY=${PUBLIC_SUPABASE_ANON_KEY}
      - SUPABASE_SERVICE_ROLE_KEY=${SUPABASE_SERVICE_ROLE_KEY}
```

### 10.3 `.gitlab-ci.yml`

```yaml
stages:
  - test
  - build
  - deploy

test:
  stage: test
  image: node:20-alpine
  before_script:
    - npm ci
  script:
    - npm run check
    - npm test -- --run

build:
  stage: build
  image: docker:27
  variables:
    DOCKER_HOST: unix:///var/run/docker.sock
  script:
    - docker build -t sveltekit-app:$CI_COMMIT_SHORT_SHA .
  only:
    - main

deploy:
  stage: deploy
  image: docker:27
  variables:
    DOCKER_HOST: unix:///var/run/docker.sock
  script:
    - docker compose down --remove-orphans || true
    - docker compose up -d --build
  only:
    - main
```

---

## 11. Gestion des secrets et variables d'environnement

### 11.1 Règle d'or

**Aucun secret ne doit jamais être commit dans Git.** Utiliser :
- Un fichier `.env` local (ajouté à `.gitignore`)
- Les **CI/CD Variables** de GitLab pour la production
- Un fichier `.env.example` versionné, sans valeurs sensibles

### 11.2 Configuration dans GitLab

**Project → Settings → CI/CD → Variables → Add variable**

Pour chaque variable :
- Cocher **Mask variable** (cache la valeur dans les logs)
- Cocher **Protect variable** (uniquement disponible sur branches protégées)

| Variable | Exemple de valeur | Stack(s) |
|----------|-------------------|----------|
| `POSTGRES_PASSWORD` | `Sup3rS3cr3t!` | Django, Next.js |
| `MYSQL_PASSWORD` | `Sup3rS3cr3t!` | Laravel |
| `MONGO_PASSWORD` | `Sup3rS3cr3t!` | MERN, FastAPI |
| `JWT_SECRET` | `<chaîne aléatoire 64 char>` | MERN, FastAPI |
| `DJANGO_SECRET_KEY` | `<chaîne Django 50 char>` | Django |
| `NEXTAUTH_SECRET` | `<chaîne aléatoire 32 char>` | Next.js |
| `APP_KEY` | `base64:...` | Laravel |
| `PUBLIC_SUPABASE_URL` | `https://xxx.supabase.co` | SvelteKit |

### 11.3 Injection au runtime via docker-compose

Les variables CI/CD GitLab sont automatiquement disponibles dans les jobs du pipeline. Pour les passer à `docker compose up` :

```yaml
deploy:
  script:
    - export POSTGRES_PASSWORD=$POSTGRES_PASSWORD
    - export DJANGO_SECRET_KEY=$DJANGO_SECRET_KEY
    - docker compose up -d --build
```

Ou utiliser un `.env` généré dynamiquement :

```yaml
deploy:
  script:
    - |
      cat > .env <<EOF
      POSTGRES_PASSWORD=$POSTGRES_PASSWORD
      DJANGO_SECRET_KEY=$DJANGO_SECRET_KEY
      EOF
    - docker compose up -d --build
```

---

## 12. Problèmes universels et solutions

### 12.1 Le job `build` ne trouve pas Docker

**Symptôme :** `docker: command not found` ou `Cannot connect to the Docker daemon`.

**Solution :** Vérifier que le runner monte bien `/var/run/docker.sock` (voir section 2.2) et que le job déclare :
```yaml
variables:
  DOCKER_HOST: unix:///var/run/docker.sock
```

### 12.2 L'app ne trouve pas la DB

**Symptôme :** `connection refused`, `Could not connect to MongoDB`, etc.

**Cause fréquente :** L'app utilise `localhost` au lieu du nom du service docker-compose.

**Solution :** Dans le `.env` ou les variables, le hostname doit être **le nom du service** (`mongo`, `postgres`, `mysql`), pas `localhost` :
```env
# ✗ Mauvais
DATABASE_URL=postgres://user:pass@localhost:5432/db

# ✓ Bon
DATABASE_URL=postgres://user:pass@postgres:5432/db
```

### 12.3 Le bind mount écrase le code

**Symptôme :** Après déploiement, l'app affiche une vieille version ou crash avec `module not found`.

**Cause :** Un volume `.:/app` dans `docker-compose.yml` écrase le code de l'image avec un répertoire vide (le runner n'a pas le code monté).

**Solution :** Ne **jamais** utiliser `.:/app` en production. Garder uniquement les volumes pour la persistance des données :
```yaml
# ✗ Mauvais en CI/CD
volumes:
  - .:/app

# ✓ Bon
volumes:
  - db_data:/app/data
```

### 12.4 Volume nommé sur fichier (SQLite)

**Symptôme :** `db.sqlite3 is not a directory`.

**Cause :** Docker ne peut pas monter un volume nommé sur un fichier.

**Solution :** Placer la DB dans un sous-répertoire et monter le répertoire :
```yaml
volumes:
  - db_data:/app/data    # ✓
# pas
  - db_data:/app/db.sqlite3  # ✗
```

### 12.5 Les migrations ne tournent pas en CI

**Symptôme :** Tests échouent avec `relation does not exist` ou `no such table`.

**Solution selon le framework :**
```yaml
# Django
- python manage.py migrate

# Laravel
- php artisan migrate --force

# Prisma (Next.js)
- npx prisma migrate deploy

# FastAPI + Alembic
- alembic upgrade head
```

### 12.6 Le frontend appelle le mauvais backend

**Symptôme :** En prod, le frontend appelle `localhost:8000` au lieu de l'IP serveur.

**Cause :** L'URL de l'API est codée en dur dans le bundle JS.

**Solution :** Utiliser une variable d'environnement **au moment du build** :
- React : `REACT_APP_API_URL` ou `VITE_API_URL`
- Next.js : `NEXT_PUBLIC_API_URL`
- Vue : `VITE_API_URL`

Dans le Dockerfile :
```dockerfile
ARG VITE_API_URL
ENV VITE_API_URL=$VITE_API_URL
RUN npm run build
```

Dans le pipeline :
```yaml
build:
  script:
    - docker build --build-arg VITE_API_URL=http://192.168.10.18:8000 -t frontend .
```

### 12.7 GitLab 502 au démarrage

**Cause :** Temps de boot normal (Puma, Rails, Sidekiq).
**Solution :** Attendre 3 à 5 minutes. Surveiller :
```bash
docker compose logs -f gitlab | grep "gitlab Reconfigured"
```

### 12.8 Le runner ne reçoit pas les jobs

**Symptôme :** Le pipeline reste en `pending`.

**Vérifications :**
```bash
docker exec gitlab-runner gitlab-runner verify
docker exec gitlab-runner gitlab-runner list
```

Vérifier dans GitLab que le runner est marqué **Active** (Project → Settings → CI/CD → Runners).

---

## 13. Checklist d'intégration IA → CI/CD

À utiliser à chaque nouveau projet généré par IA :

### Phase 1 — Réception du code

- [ ] Télécharger / extraire le code de l'IA (Emergent, v0, Bolt, etc.)
- [ ] Identifier le stack (frontend, backend, DB)
- [ ] Vérifier que le code tourne en local (au minimum un `npm install` / `pip install` + lancement)
- [ ] Lancer les tests existants s'il y en a

### Phase 2 — Préparation infra

- [ ] Créer / vérifier le `Dockerfile` (un par service)
- [ ] Créer le `docker-compose.yml` avec tous les services (app + DB + cache éventuel)
- [ ] Créer le `.dockerignore` (exclure `node_modules`, `.git`, `__pycache__`, etc.)
- [ ] Créer le `.env.example` avec toutes les variables nécessaires
- [ ] Ajouter `.env` dans le `.gitignore`
- [ ] Tester `docker compose up -d` en local

### Phase 3 — Configuration GitLab

- [ ] Créer le projet sur GitLab
- [ ] Initialiser le dépôt local et pousser
- [ ] Vérifier qu'au moins un runner est disponible et actif
- [ ] Créer les CI/CD Variables (secrets, mots de passe, clés)
- [ ] Créer le `.gitlab-ci.yml` adapté au stack (utiliser un des templates ci-dessus)

### Phase 4 — Premier pipeline

- [ ] Pousser un commit pour déclencher le pipeline
- [ ] Vérifier le stage `test` (corriger les tests si besoin)
- [ ] Vérifier le stage `build` (l'image doit se construire sans erreur)
- [ ] Vérifier le stage `deploy` (l'app doit répondre sur son port)
- [ ] Tester l'endpoint de santé : `curl http://192.168.10.18:<PORT>/health` (ou équivalent)

### Phase 5 — Production

- [ ] Configurer les sauvegardes des volumes Docker (DB)
- [ ] Mettre en place un reverse proxy (Nginx / Traefik / Caddy) si besoin de HTTPS
- [ ] Documenter les commandes de maintenance dans un `OPERATIONS.md`
- [ ] Configurer le monitoring (logs centralisés, alertes)

---

## Récapitulatif des images Docker par stack

| Stack | Image test | Image runtime | Port app |
|-------|------------|---------------|----------|
| MERN | `node:20-alpine` | `node:20-alpine` + `nginx:alpine` | 5000 / 8001 |
| React + Django | `python:3.12-slim` + `node:20-alpine` | `python:3.12-slim` + `nginx:alpine` | 8000 / 8002 |
| React + FastAPI | `python:3.12-slim` + `node:20-alpine` | `python:3.12-slim` + `nginx:alpine` | 8000 / 8003 |
| Next.js | `node:20-alpine` | `node:20-alpine` | 3000 |
| Vue + Laravel | `php:8.3-cli-alpine` + `node:20-alpine` | `php:8.3-fpm-alpine` + `nginx:alpine` | 8004 / 8005 |
| SvelteKit + Supabase | `node:20-alpine` | `node:20-alpine` | 3000 |

---

## En résumé

L'infrastructure GitLab + Runner est **identique pour tous les stacks**. Seuls les fichiers `Dockerfile`, `docker-compose.yml` et `.gitlab-ci.yml` changent selon la techno. Les templates fournis dans cette documentation couvrent les cas les plus courants en 2026 — il suffit de copier celui qui correspond au stack généré par l'IA, d'ajuster les noms de services et les ports, et de pousser.

Le workflow reste invariablement : **génération IA → ajout des fichiers d'infra → push GitLab → pipeline auto → app live**.

---

*Documentation générique CI/CD — Avril 2026*