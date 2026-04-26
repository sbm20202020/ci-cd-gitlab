#!/usr/bin/env bash
# ════════════════════════════════════════════════════════════════════════════
#  bootstrap.sh
# ────────────────────────────────────────────────────────────────────────────
#  Détecte automatiquement le stack d'un projet généré par IA (Emergent, v0,
#  Bolt, Lovable, Cursor, ChatGPT, Claude, etc.) et génère les fichiers
#  d'infrastructure nécessaires pour un déploiement CI/CD GitLab + Docker :
#
#    • Dockerfile (un par service)
#    • docker-compose.yml
#    • .gitlab-ci.yml
#    • .dockerignore
#    • .env.example
#
#  Stacks supportés :
#    1. MERN              (Mongo + Express + React + Node)
#    2. React + Django    + PostgreSQL
#    3. React + FastAPI   + MongoDB
#    4. Next.js full-stack (avec Postgres + Prisma)
#    5. Vue + Laravel     + MySQL
#    6. SvelteKit         + Supabase
#
#  Usage :
#    ./bootstrap.sh                  Mode auto-détection interactif
#    ./bootstrap.sh --stack mern     Forcer un stack
#    ./bootstrap.sh --dry-run        Afficher ce qui serait fait sans rien créer
#    ./bootstrap.sh --force          Écraser les fichiers existants sans demander
#    ./bootstrap.sh --help           Aide
#
#  Auteur : Bienvenue Mulebo — Avril 2026
# ════════════════════════════════════════════════════════════════════════════

set -euo pipefail

# ─── Couleurs ───────────────────────────────────────────────────────────────
if [[ -t 1 ]]; then
    BOLD=$'\033[1m'; DIM=$'\033[2m'; RESET=$'\033[0m'
    RED=$'\033[31m'; GREEN=$'\033[32m'; YELLOW=$'\033[33m'
    BLUE=$'\033[34m'; MAGENTA=$'\033[35m'; CYAN=$'\033[36m'
else
    BOLD=""; DIM=""; RESET=""; RED=""; GREEN=""; YELLOW=""
    BLUE=""; MAGENTA=""; CYAN=""
fi

log()    { echo "${CYAN}▸${RESET} $*"; }
info()   { echo "${BLUE}ℹ${RESET} $*"; }
warn()   { echo "${YELLOW}⚠${RESET} $*"; }
ok()     { echo "${GREEN}✓${RESET} $*"; }
err()    { echo "${RED}✗${RESET} $*" >&2; }
header() { echo; echo "${BOLD}${MAGENTA}═══ $* ═══${RESET}"; }

# ─── Variables globales ─────────────────────────────────────────────────────
DRY_RUN=0
FORCE=0
FORCED_STACK=""
PROJECT_NAME=""
SERVER_IP="203.0.113.10"
DETECTED_STACK=""

# ─── Parsing des arguments ──────────────────────────────────────────────────
print_help() {
    sed -n '2,30p' "$0" | sed 's/^# \?//'
    exit 0
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --dry-run)  DRY_RUN=1; shift ;;
        --force)    FORCE=1; shift ;;
        --stack)    FORCED_STACK="${2:-}"; shift 2 ;;
        --ip)       SERVER_IP="${2:-}"; shift 2 ;;
        --name)     PROJECT_NAME="${2:-}"; shift 2 ;;
        --help|-h)  print_help ;;
        *) err "Argument inconnu : $1"; exit 1 ;;
    esac
done

# ─── Helpers ────────────────────────────────────────────────────────────────
ask() {
    local prompt="$1" default="${2:-}" answer
    if [[ -n "$default" ]]; then
        read -r -p "${BOLD}? ${RESET}$prompt ${DIM}[$default]${RESET} " answer
        echo "${answer:-$default}"
    else
        read -r -p "${BOLD}? ${RESET}$prompt " answer
        echo "$answer"
    fi
}

confirm() {
    local prompt="$1" answer
    read -r -p "${BOLD}? ${RESET}$prompt ${DIM}[y/N]${RESET} " answer
    [[ "${answer,,}" == "y" || "${answer,,}" == "yes" || "${answer,,}" == "o" || "${answer,,}" == "oui" ]]
}

write_file() {
    local path="$1" content="$2"
    if [[ -e "$path" && $FORCE -eq 0 ]]; then
        if ! confirm "Le fichier ${YELLOW}$path${RESET} existe déjà. L'écraser ?"; then
            warn "Conservé : $path"
            return 0
        fi
    fi
    if [[ $DRY_RUN -eq 1 ]]; then
        info "[dry-run] créerait : $path ($(echo "$content" | wc -l) lignes)"
        return 0
    fi
    mkdir -p "$(dirname "$path")"
    printf '%s' "$content" > "$path"
    ok "Créé : $path"
}

# ─── Détection du stack ─────────────────────────────────────────────────────
has_dep() {
    # has_dep <fichier> <pattern>
    [[ -f "$1" ]] && grep -qiE "$2" "$1" 2>/dev/null
}

detect_stack() {
    # Renvoie le nom du stack détecté

    # ── Next.js (full-stack) ──
    if [[ -f "next.config.js" || -f "next.config.mjs" || -f "next.config.ts" ]] || \
       has_dep "package.json" '"next"\s*:'; then
        echo "nextjs"; return
    fi

    # ── SvelteKit ──
    if [[ -f "svelte.config.js" ]] || has_dep "package.json" '@sveltejs/kit'; then
        echo "sveltekit"; return
    fi

    # ── Vue + Laravel ──
    if [[ -f "backend/artisan" || -f "artisan" ]]; then
        echo "vue-laravel"; return
    fi

    # ── React + Django ──
    if [[ (-f "backend/manage.py" || -f "server/manage.py" || -f "api/manage.py") && \
          (-d "frontend" || -d "client") ]]; then
        echo "react-django"; return
    fi

    # ── React + FastAPI ──
    if [[ -d "backend" || -d "server" || -d "api" ]]; then
        for dir in backend server api; do
            if [[ -f "$dir/main.py" ]] && has_dep "$dir/requirements.txt" '^fastapi'; then
                if [[ -d "frontend" || -d "client" ]]; then
                    echo "react-fastapi"; return
                fi
            fi
        done
    fi

    # ── MERN ──
    if [[ (-d "client" && -d "server") || (-d "frontend" && -d "backend") ]]; then
        for be in server backend; do
            if has_dep "$be/package.json" '"express"|"mongoose"'; then
                echo "mern"; return
            fi
        done
    fi

    # Single package.json MERN-like
    if has_dep "package.json" '"express"' && has_dep "package.json" '"mongoose"|"mongodb"'; then
        echo "mern-mono"; return
    fi

    # ── Django seul ──
    if [[ -f "manage.py" ]]; then
        echo "django"; return
    fi

    # ── FastAPI seul ──
    if [[ -f "main.py" ]] && has_dep "requirements.txt" '^fastapi'; then
        echo "fastapi"; return
    fi

    echo "unknown"
}

# ─── Fichiers communs ───────────────────────────────────────────────────────
gen_dockerignore_node() {
    write_file ".dockerignore" "node_modules
npm-debug.log
.next
.nuxt
dist
build
.env
.env.local
.git
.gitignore
.vscode
.idea
README.md
Dockerfile*
docker-compose*.yml
.dockerignore
coverage
.DS_Store
"
}

gen_dockerignore_python() {
    write_file ".dockerignore" "__pycache__
*.pyc
*.pyo
*.pyd
.Python
*.egg-info
.pytest_cache
.coverage
htmlcov
venv
.venv
env
.env
.git
.gitignore
.vscode
.idea
README.md
Dockerfile*
docker-compose*.yml
.dockerignore
node_modules
.DS_Store
"
}

gen_dockerignore_php() {
    write_file ".dockerignore" "vendor
node_modules
.env
.env.local
.git
.gitignore
storage/logs/*
storage/framework/cache/*
storage/framework/sessions/*
storage/framework/views/*
.phpunit.result.cache
README.md
Dockerfile*
docker-compose*.yml
.dockerignore
.DS_Store
"
}

# ════════════════════════════════════════════════════════════════════════════
#  GÉNÉRATEURS PAR STACK
# ════════════════════════════════════════════════════════════════════════════

# ─── 1. MERN ────────────────────────────────────────────────────────────────
gen_mern() {
    local fe_dir be_dir
    fe_dir=$([[ -d "client" ]] && echo "client" || echo "frontend")
    be_dir=$([[ -d "server" ]] && echo "server" || echo "backend")

    info "Frontend : $fe_dir/  |  Backend : $be_dir/"

    write_file "Dockerfile.server" "FROM node:20-alpine

WORKDIR /app

COPY ${be_dir}/package*.json ./
RUN npm ci --omit=dev

COPY ${be_dir}/ .

EXPOSE 5000

CMD [\"node\", \"index.js\"]
"

    write_file "Dockerfile.client" "FROM node:20-alpine AS builder
WORKDIR /app
COPY ${fe_dir}/package*.json ./
RUN npm ci
COPY ${fe_dir}/ .
RUN npm run build

FROM nginx:alpine
COPY --from=builder /app/build /usr/share/nginx/html
EXPOSE 80
"

    write_file "docker-compose.yml" "services:
  mongo:
    image: mongo:7
    container_name: ${PROJECT_NAME}-mongo
    restart: unless-stopped
    volumes:
      - mongo_data:/data/db
    environment:
      - MONGO_INITDB_ROOT_USERNAME=admin
      - MONGO_INITDB_ROOT_PASSWORD=\${MONGO_PASSWORD}

  server:
    build:
      context: .
      dockerfile: Dockerfile.server
    container_name: ${PROJECT_NAME}-server
    restart: unless-stopped
    ports:
      - \"5000:5000\"
    environment:
      - MONGO_URI=mongodb://admin:\${MONGO_PASSWORD}@mongo:27017/${PROJECT_NAME}?authSource=admin
      - JWT_SECRET=\${JWT_SECRET}
      - NODE_ENV=production
    depends_on:
      - mongo

  client:
    build:
      context: .
      dockerfile: Dockerfile.client
    container_name: ${PROJECT_NAME}-client
    restart: unless-stopped
    ports:
      - \"8001:80\"
    depends_on:
      - server

volumes:
  mongo_data:
"

    write_file ".env.example" "# Mot de passe MongoDB (root)
MONGO_PASSWORD=changeme

# Secret pour les JWT (générer avec : openssl rand -hex 32)
JWT_SECRET=changeme
"

    write_file ".gitlab-ci.yml" "stages:
  - test
  - build
  - deploy

variables:
  IMAGE_TAG: \$CI_COMMIT_SHORT_SHA

test_server:
  stage: test
  image: node:20-alpine
  before_script:
    - cd ${be_dir} && npm ci
  script:
    - npm test --if-present

test_client:
  stage: test
  image: node:20-alpine
  before_script:
    - cd ${fe_dir} && npm ci
  script:
    - npm test --if-present -- --watchAll=false

build:
  stage: build
  image: docker:27
  variables:
    DOCKER_HOST: unix:///var/run/docker.sock
  script:
    - docker build -f Dockerfile.server -t ${PROJECT_NAME}-server:\$IMAGE_TAG .
    - docker build -f Dockerfile.client -t ${PROJECT_NAME}-client:\$IMAGE_TAG .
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
  environment:
    name: production
    url: http://${SERVER_IP}:8001
  only:
    - main
"

    gen_dockerignore_node
}

# ─── 2. React + Django ──────────────────────────────────────────────────────
gen_react_django() {
    local fe_dir be_dir
    fe_dir=$([[ -d "frontend" ]] && echo "frontend" || echo "client")
    for dir in backend server api; do
        if [[ -f "$dir/manage.py" ]]; then be_dir="$dir"; break; fi
    done

    info "Frontend : $fe_dir/  |  Backend : $be_dir/ (Django)"

    write_file "${be_dir}/Dockerfile" "FROM python:3.12-slim

ENV PYTHONDONTWRITEBYTECODE=1 \\
    PYTHONUNBUFFERED=1

WORKDIR /app

RUN apt-get update && apt-get install -y --no-install-recommends \\
    libpq-dev gcc curl && \\
    rm -rf /var/lib/apt/lists/*

COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY . .

RUN python manage.py collectstatic --noinput || true

EXPOSE 8000

CMD [\"gunicorn\", \"config.wsgi:application\", \"--bind\", \"0.0.0.0:8000\", \"--workers\", \"3\"]
"

    write_file "${fe_dir}/Dockerfile" "FROM node:20-alpine AS builder
WORKDIR /app
COPY package*.json ./
RUN npm ci
COPY . .
ARG VITE_API_URL
ENV VITE_API_URL=\$VITE_API_URL
RUN npm run build

FROM nginx:alpine
COPY --from=builder /app/dist /usr/share/nginx/html
EXPOSE 80
"

    write_file "docker-compose.yml" "services:
  postgres:
    image: postgres:16-alpine
    container_name: ${PROJECT_NAME}-postgres
    restart: unless-stopped
    volumes:
      - pg_data:/var/lib/postgresql/data
    environment:
      - POSTGRES_DB=appdb
      - POSTGRES_USER=appuser
      - POSTGRES_PASSWORD=\${POSTGRES_PASSWORD}

  backend:
    build:
      context: ./${be_dir}
    container_name: ${PROJECT_NAME}-backend
    restart: unless-stopped
    ports:
      - \"8000:8000\"
    environment:
      - DATABASE_URL=postgres://appuser:\${POSTGRES_PASSWORD}@postgres:5432/appdb
      - DJANGO_SECRET_KEY=\${DJANGO_SECRET_KEY}
      - DEBUG=False
      - ALLOWED_HOSTS=*
    depends_on:
      - postgres
    command: >
      sh -c \"python manage.py migrate &&
             gunicorn config.wsgi:application --bind 0.0.0.0:8000 --workers 3\"

  frontend:
    build:
      context: ./${fe_dir}
    container_name: ${PROJECT_NAME}-frontend
    restart: unless-stopped
    ports:
      - \"8002:80\"
    depends_on:
      - backend

volumes:
  pg_data:
"

    write_file ".env.example" "# Mot de passe PostgreSQL
POSTGRES_PASSWORD=changeme

# Clé secrète Django (générer avec : python -c 'import secrets; print(secrets.token_urlsafe(50))')
DJANGO_SECRET_KEY=changeme
"

    write_file ".gitlab-ci.yml" "stages:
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
    - cd ${be_dir} && pip install -r requirements.txt --quiet
  script:
    - python manage.py migrate
    - python manage.py test

test_frontend:
  stage: test
  image: node:20-alpine
  before_script:
    - cd ${fe_dir} && npm ci
  script:
    - npm test --if-present -- --run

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
  environment:
    name: production
    url: http://${SERVER_IP}:8002
  only:
    - main
"

    gen_dockerignore_python
}

# ─── 3. React + FastAPI ─────────────────────────────────────────────────────
gen_react_fastapi() {
    local fe_dir be_dir
    fe_dir=$([[ -d "frontend" ]] && echo "frontend" || echo "client")
    for dir in backend server api; do
        if [[ -f "$dir/main.py" ]]; then be_dir="$dir"; break; fi
    done

    info "Frontend : $fe_dir/  |  Backend : $be_dir/ (FastAPI)"

    write_file "${be_dir}/Dockerfile" "FROM python:3.12-slim

WORKDIR /app

RUN apt-get update && apt-get install -y --no-install-recommends curl \\
    && rm -rf /var/lib/apt/lists/*

COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY . .

EXPOSE 8000

CMD [\"uvicorn\", \"main:app\", \"--host\", \"0.0.0.0\", \"--port\", \"8000\", \"--workers\", \"2\"]
"

    write_file "${fe_dir}/Dockerfile" "FROM node:20-alpine AS builder
WORKDIR /app
COPY package*.json ./
RUN npm ci
COPY . .
ARG VITE_API_URL
ENV VITE_API_URL=\$VITE_API_URL
RUN npm run build

FROM nginx:alpine
COPY --from=builder /app/dist /usr/share/nginx/html
EXPOSE 80
"

    write_file "docker-compose.yml" "services:
  mongo:
    image: mongo:7
    container_name: ${PROJECT_NAME}-mongo
    restart: unless-stopped
    volumes:
      - mongo_data:/data/db
    environment:
      - MONGO_INITDB_ROOT_USERNAME=admin
      - MONGO_INITDB_ROOT_PASSWORD=\${MONGO_PASSWORD}

  backend:
    build:
      context: ./${be_dir}
    container_name: ${PROJECT_NAME}-backend
    restart: unless-stopped
    ports:
      - \"8000:8000\"
    environment:
      - MONGO_URI=mongodb://admin:\${MONGO_PASSWORD}@mongo:27017/?authSource=admin
      - JWT_SECRET=\${JWT_SECRET}
    depends_on:
      - mongo

  frontend:
    build:
      context: ./${fe_dir}
    container_name: ${PROJECT_NAME}-frontend
    restart: unless-stopped
    ports:
      - \"8003:80\"
    depends_on:
      - backend

volumes:
  mongo_data:
"

    write_file ".env.example" "MONGO_PASSWORD=changeme
JWT_SECRET=changeme
"

    write_file ".gitlab-ci.yml" "stages:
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
    - cd ${be_dir} && pip install -r requirements.txt --quiet
  script:
    - pytest -v || true

test_frontend:
  stage: test
  image: node:20-alpine
  before_script:
    - cd ${fe_dir} && npm ci
  script:
    - npm test --if-present -- --run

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
  environment:
    name: production
    url: http://${SERVER_IP}:8003
  only:
    - main
"

    gen_dockerignore_python
}

# ─── 4. Next.js ─────────────────────────────────────────────────────────────
gen_nextjs() {
    info "Détecté : Next.js full-stack"

    if ! grep -q "output.*standalone" next.config.* 2>/dev/null; then
        warn "Pense à ajouter ${BOLD}output: 'standalone'${RESET} dans next.config.js"
    fi

    write_file "Dockerfile" "FROM node:20-alpine AS deps
WORKDIR /app
COPY package*.json ./
RUN npm ci

FROM node:20-alpine AS builder
WORKDIR /app
COPY --from=deps /app/node_modules ./node_modules
COPY . .
RUN npm run build

FROM node:20-alpine AS runner
WORKDIR /app
ENV NODE_ENV=production
COPY --from=builder /app/public ./public
COPY --from=builder /app/.next/standalone ./
COPY --from=builder /app/.next/static ./.next/static
EXPOSE 3000
CMD [\"node\", \"server.js\"]
"

    local has_prisma=0
    [[ -d "prisma" ]] && has_prisma=1

    write_file "docker-compose.yml" "services:
  postgres:
    image: postgres:16-alpine
    container_name: ${PROJECT_NAME}-postgres
    restart: unless-stopped
    volumes:
      - pg_data:/var/lib/postgresql/data
    environment:
      - POSTGRES_DB=${PROJECT_NAME}
      - POSTGRES_USER=app
      - POSTGRES_PASSWORD=\${POSTGRES_PASSWORD}

  app:
    build: .
    container_name: ${PROJECT_NAME}-app
    restart: unless-stopped
    ports:
      - \"3000:3000\"
    environment:
      - DATABASE_URL=postgres://app:\${POSTGRES_PASSWORD}@postgres:5432/${PROJECT_NAME}
      - NEXTAUTH_SECRET=\${NEXTAUTH_SECRET}
      - NEXTAUTH_URL=http://${SERVER_IP}:3000
    depends_on:
      - postgres

volumes:
  pg_data:
"

    write_file ".env.example" "# Mot de passe PostgreSQL
POSTGRES_PASSWORD=changeme

# Secret NextAuth (générer avec : openssl rand -base64 32)
NEXTAUTH_SECRET=changeme
"

    local prisma_step=""
    [[ $has_prisma -eq 1 ]] && prisma_step="    - docker compose exec -T app npx prisma migrate deploy || true"

    write_file ".gitlab-ci.yml" "stages:
  - test
  - build
  - deploy

test:
  stage: test
  image: node:20-alpine
  before_script:
    - npm ci
  script:
    - npm run lint --if-present
    - npm test --if-present -- --run

build:
  stage: build
  image: docker:27
  variables:
    DOCKER_HOST: unix:///var/run/docker.sock
  script:
    - docker build -t ${PROJECT_NAME}:\$CI_COMMIT_SHORT_SHA .
    - docker tag ${PROJECT_NAME}:\$CI_COMMIT_SHORT_SHA ${PROJECT_NAME}:latest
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
${prisma_step}
  environment:
    name: production
    url: http://${SERVER_IP}:3000
  only:
    - main
"

    gen_dockerignore_node
}

# ─── 5. Vue + Laravel ───────────────────────────────────────────────────────
gen_vue_laravel() {
    local fe_dir be_dir
    fe_dir=$([[ -d "frontend" ]] && echo "frontend" || echo "client")
    be_dir=$([[ -f "backend/artisan" ]] && echo "backend" || echo ".")

    info "Frontend : $fe_dir/  |  Backend : ${be_dir}/ (Laravel)"

    write_file "${be_dir}/Dockerfile" "FROM php:8.3-fpm-alpine

RUN apk add --no-cache \\
    nginx supervisor git unzip \\
    libpng-dev libzip-dev icu-dev oniguruma-dev

RUN docker-php-ext-install pdo_mysql gd zip intl bcmath mbstring

COPY --from=composer:2 /usr/bin/composer /usr/bin/composer

WORKDIR /var/www/html

COPY composer*.json ./
RUN composer install --no-dev --no-scripts --no-autoloader --prefer-dist

COPY . .
RUN composer dump-autoload --optimize \\
    && chown -R www-data:www-data storage bootstrap/cache

EXPOSE 80

CMD php-fpm -D && nginx -g 'daemon off;'
"

    [[ "$fe_dir" != "." ]] && write_file "${fe_dir}/Dockerfile" "FROM node:20-alpine AS builder
WORKDIR /app
COPY package*.json ./
RUN npm ci
COPY . .
RUN npm run build

FROM nginx:alpine
COPY --from=builder /app/dist /usr/share/nginx/html
EXPOSE 80
"

    write_file "docker-compose.yml" "services:
  mysql:
    image: mysql:8.0
    container_name: ${PROJECT_NAME}-mysql
    restart: unless-stopped
    volumes:
      - mysql_data:/var/lib/mysql
    environment:
      - MYSQL_DATABASE=laravel
      - MYSQL_USER=laravel
      - MYSQL_PASSWORD=\${MYSQL_PASSWORD}
      - MYSQL_ROOT_PASSWORD=\${MYSQL_ROOT_PASSWORD}

  backend:
    build:
      context: ./${be_dir}
    container_name: ${PROJECT_NAME}-backend
    restart: unless-stopped
    ports:
      - \"8004:80\"
    environment:
      - APP_KEY=\${APP_KEY}
      - APP_ENV=production
      - DB_HOST=mysql
      - DB_DATABASE=laravel
      - DB_USERNAME=laravel
      - DB_PASSWORD=\${MYSQL_PASSWORD}
    depends_on:
      - mysql

  frontend:
    build:
      context: ./${fe_dir}
    container_name: ${PROJECT_NAME}-frontend
    restart: unless-stopped
    ports:
      - \"8005:80\"
    depends_on:
      - backend

volumes:
  mysql_data:
"

    write_file ".env.example" "# Mots de passe MySQL
MYSQL_PASSWORD=changeme
MYSQL_ROOT_PASSWORD=changeme

# Clé Laravel (générer avec : php artisan key:generate --show)
APP_KEY=base64:CHANGEME
"

    write_file ".gitlab-ci.yml" "stages:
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
    - cd ${be_dir} && composer install --prefer-dist --no-progress
    - cp .env.example .env && php artisan key:generate
  script:
    - php artisan migrate --force
    - php artisan test

test_frontend:
  stage: test
  image: node:20-alpine
  before_script:
    - cd ${fe_dir} && npm ci
  script:
    - npm run test:unit --if-present -- --run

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
  environment:
    name: production
    url: http://${SERVER_IP}:8005
  only:
    - main
"

    gen_dockerignore_php
}

# ─── 6. SvelteKit ───────────────────────────────────────────────────────────
gen_sveltekit() {
    info "Détecté : SvelteKit"

    write_file "Dockerfile" "FROM node:20-alpine AS builder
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
CMD [\"node\", \"build\"]
"

    write_file "docker-compose.yml" "services:
  app:
    build: .
    container_name: ${PROJECT_NAME}-app
    restart: unless-stopped
    ports:
      - \"3000:3000\"
    environment:
      - PUBLIC_SUPABASE_URL=\${PUBLIC_SUPABASE_URL}
      - PUBLIC_SUPABASE_ANON_KEY=\${PUBLIC_SUPABASE_ANON_KEY}
      - SUPABASE_SERVICE_ROLE_KEY=\${SUPABASE_SERVICE_ROLE_KEY}
"

    write_file ".env.example" "# Configuration Supabase
PUBLIC_SUPABASE_URL=https://votre-projet.supabase.co
PUBLIC_SUPABASE_ANON_KEY=changeme
SUPABASE_SERVICE_ROLE_KEY=changeme
"

    write_file ".gitlab-ci.yml" "stages:
  - test
  - build
  - deploy

test:
  stage: test
  image: node:20-alpine
  before_script:
    - npm ci
  script:
    - npm run check --if-present
    - npm test --if-present -- --run

build:
  stage: build
  image: docker:27
  variables:
    DOCKER_HOST: unix:///var/run/docker.sock
  script:
    - docker build -t ${PROJECT_NAME}:\$CI_COMMIT_SHORT_SHA .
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
  environment:
    name: production
    url: http://${SERVER_IP}:3000
  only:
    - main
"

    gen_dockerignore_node
}

# ════════════════════════════════════════════════════════════════════════════
#  PROGRAMME PRINCIPAL
# ════════════════════════════════════════════════════════════════════════════

main() {
    header "Bootstrap CI/CD — Détection du stack"

    # Nom du projet par défaut = nom du répertoire courant
    if [[ -z "$PROJECT_NAME" ]]; then
        PROJECT_NAME=$(basename "$PWD" | tr '[:upper:]' '[:lower:]' | tr -c '[:alnum:]-' '-' | sed 's/-\+/-/g; s/^-\|-$//g')
    fi

    # ── Détection automatique ──
    if [[ -n "$FORCED_STACK" ]]; then
        DETECTED_STACK="$FORCED_STACK"
        info "Stack forcé : ${BOLD}$DETECTED_STACK${RESET}"
    else
        log "Analyse du projet…"
        DETECTED_STACK=$(detect_stack)

        if [[ "$DETECTED_STACK" == "unknown" ]]; then
            err "Stack non reconnu automatiquement."
            echo
            echo "Stacks supportés :"
            echo "  ${BOLD}mern${RESET}           → MongoDB + Express + React + Node"
            echo "  ${BOLD}react-django${RESET}   → React + Django + PostgreSQL"
            echo "  ${BOLD}react-fastapi${RESET}  → React + FastAPI + MongoDB"
            echo "  ${BOLD}nextjs${RESET}         → Next.js full-stack"
            echo "  ${BOLD}vue-laravel${RESET}    → Vue + Laravel + MySQL"
            echo "  ${BOLD}sveltekit${RESET}      → SvelteKit + Supabase"
            echo
            DETECTED_STACK=$(ask "Quel stack utiliser ?" "")
            [[ -z "$DETECTED_STACK" ]] && { err "Aucun stack fourni"; exit 1; }
        else
            ok "Stack détecté : ${BOLD}${GREEN}$DETECTED_STACK${RESET}"
        fi
    fi

    # ── Confirmation des paramètres ──
    echo
    info "Paramètres :"
    echo "    Projet      : ${BOLD}$PROJECT_NAME${RESET}"
    echo "    Stack       : ${BOLD}$DETECTED_STACK${RESET}"
    echo "    IP serveur  : ${BOLD}$SERVER_IP${RESET}"
    [[ $DRY_RUN -eq 1 ]] && warn "Mode dry-run : aucun fichier ne sera créé"
    echo

    if [[ $DRY_RUN -eq 0 && $FORCE -eq 0 ]]; then
        confirm "Continuer ?" || { warn "Abandonné"; exit 0; }
    fi

    # ── Génération ──
    header "Génération des fichiers"

    case "$DETECTED_STACK" in
        mern|mern-mono)         gen_mern ;;
        react-django|django)    gen_react_django ;;
        react-fastapi|fastapi)  gen_react_fastapi ;;
        nextjs|next)            gen_nextjs ;;
        vue-laravel|laravel)    gen_vue_laravel ;;
        sveltekit|svelte)       gen_sveltekit ;;
        *) err "Stack inconnu : $DETECTED_STACK"; exit 1 ;;
    esac

    # ── Résumé final ──
    header "Terminé"
    echo
    echo "${GREEN}${BOLD}Prochaines étapes :${RESET}"
    echo
    echo "  ${DIM}1.${RESET} Copier ${BOLD}.env.example${RESET} vers ${BOLD}.env${RESET} et y mettre des vrais secrets :"
    echo "     ${CYAN}cp .env.example .env && \$EDITOR .env${RESET}"
    echo
    echo "  ${DIM}2.${RESET} Tester en local :"
    echo "     ${CYAN}docker compose up -d --build${RESET}"
    echo "     ${CYAN}docker compose ps${RESET}"
    echo
    echo "  ${DIM}3.${RESET} Initialiser Git et pousser sur GitLab :"
    echo "     ${CYAN}git init && git add . && git commit -m 'chore: bootstrap CI/CD'${RESET}"
    echo "     ${CYAN}git remote add origin http://${SERVER_IP}:8080/<user>/${PROJECT_NAME}.git${RESET}"
    echo "     ${CYAN}git push -u origin main${RESET}"
    echo
    echo "  ${DIM}4.${RESET} Configurer les variables CI/CD sur GitLab :"
    echo "     ${DIM}Project → Settings → CI/CD → Variables → ajouter celles de .env.example${RESET}"
    echo
    ok "Bonne CI/CD ! 🚀"
}

main "$@"
