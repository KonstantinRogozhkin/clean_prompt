#!/bin/bash

# =============================================================================
# CONFIGURATION & SETUP
# =============================================================================

# 1. Автоматическое определение имени проекта
PROJECT_NAME=${PROJECT_NAME:-$(basename "$(pwd)")}

# 2. Загрузка .env (Критично для Dokploy)
if [ -f .env ]; then
    export $(grep -v '^#' .env | xargs)
fi

# 3. Определение режима
# Если есть токен Dokploy - включаем режим dokploy, иначе split
if [ -n "$DOKPLOY_API_TOKEN" ] && [ -n "$DOKPLOY_URL" ]; then
    MODE=${MODE:-dokploy}
else
    MODE=${MODE:-split}
fi

# Отключение копирования в буфер по умолчанию (безопасность)
NO_COPY=${NO_COPY:-true}

# =============================================================================
# EXCLUSION PATTERNS (JS/TS + Python + macOS)
# =============================================================================

EXCLUDE_PATTERNS=(
    # --- System & Tools ---
    "**/.git/"
    "**/.neira/**"                # Self-exclusion
    "**/backups/**"
    "**/.DS_Store"                # macOS specific
    "**/.env"                     # SECURITY: Never export env files
    "**/.env.*"
    "**/generate_clean_prompt.sh" # Self-exclusion
    "**/.cursor/**"
    "**/.vscode/**"
    "**/.idea/**"

    # --- Node.js / JS / TS ---
    "**/node_modules/**"
    "**/.next/**"
    "**/dist/**"
    "**/build/**"
    "**/coverage/**"
    "**/package-lock.json"
    "**/yarn.lock"
    "**/pnpm-lock.yaml"
    "**/*.min.js"

    # --- Python ---
    "**/__pycache__/"
    "**/*.pyc"
    "**/.pytest_cache/"
    "**/venv/"
    "**/.venv/"
    "**/htmlcov/"
    "**/*.egg-info/"
    "**/poetry.lock"
    "**/Pipfile.lock"

    # --- Binary & Media ---
    "**/*.jpg" "**/*.jpeg" "**/*.png" "**/*.gif" "**/*.webp" "**/*.ico" "**/*.svg"
    "**/*.mp4" "**/*.mov" "**/*.mp3"
    "**/*.pdf" "**/*.zip" "**/*.tar.gz" "**/*.woff" "**/*.woff2" "**/*.ttf" "**/*.eot"
)

# Сборка паттернов в строку для code2prompt
EXCLUDE_ARGS=""
for pattern in "${EXCLUDE_PATTERNS[@]}"; do
    EXCLUDE_ARGS="$EXCLUDE_ARGS --exclude \"$pattern\""
done

# =============================================================================
# PATHS & DIRECTORIES
# =============================================================================

DATE=$(date +"%Y-%m-%d")
TIME=$(date +"%H%M")
VERSION="v${TIME}"
EXPORT_BASE=".neira/export_code/$DATE/$VERSION"
mkdir -p "$EXPORT_BASE"

echo "🚀 Starting Code2Prompt generation for: $PROJECT_NAME"
echo "📍 Mode: $MODE"
echo "📂 Output: $EXPORT_BASE"

# =============================================================================
# FUNCTION: GENERATE APP & DOCS
# =============================================================================

generate_split() {
    # 1. APP FILE (Code ONLY)
    # Exclude markdown and text files explicitly from the app bundle
    APP_FILE="$EXPORT_BASE/${VERSION}-${DATE}-${PROJECT_NAME}-app.txt"
    echo "Processing APP file..."
    
    # Eval usage required to handle the quoted arguments correctly
    eval code2prompt . \
        $EXCLUDE_ARGS \
        --exclude "\"**/*.md\"" \
        --exclude "\"**/*.txt\"" \
        --output-file "\"$APP_FILE\"" \
        --no-clipboard

    # 2. DOCS FILE (Docs ONLY)
    # Explicitly include ONLY md and txt
    DOCS_FILE="$EXPORT_BASE/${VERSION}-${DATE}-${PROJECT_NAME}-docs.txt"
    echo "Processing DOCS file..."
    
    eval code2prompt . \
        $EXCLUDE_ARGS \
        --include "\"**/*.md\"" \
        --include "\"**/*.txt\"" \
        --output-file "\"$DOCS_FILE\"" \
        --no-clipboard
}

generate_single() {
    SINGLE_FILE="$EXPORT_BASE/${VERSION}-${DATE}-${PROJECT_NAME}.txt"
    echo "Processing SINGLE file..."
    eval code2prompt . $EXCLUDE_ARGS --output-file "\"$SINGLE_FILE\"" --no-clipboard
}

# =============================================================================
# EXECUTION
# =============================================================================

if [ "$MODE" == "single" ]; then
    generate_single
else
    # Default is split (used for both 'split' and 'dokploy' modes)
    generate_split
fi

# =============================================================================
# DOKPLOY INTEGRATION
# =============================================================================

if [ "$MODE" == "dokploy" ]; then
    echo "☁️  Fetching Dokploy Infrastructure Data..."
    
    DOKPLOY_FILE="$EXPORT_BASE/${VERSION}-${DATE}-${PROJECT_NAME}-dokploy.md"
    COMBINED_FILE="$EXPORT_BASE/${VERSION}-${DATE}-${PROJECT_NAME}-combined.txt"

    # Проверка наличия токенов (уже загружены из .env)
    if [ -z "$DOKPLOY_API_TOKEN" ]; then
        echo "❌ Error: DOKPLOY_API_TOKEN is missing in .env"
        exit 1
    fi

    {
        echo "# DOKPLOY INFRASTRUCTURE EXPORT"
        echo "Date: $DATE $TIME"
        echo "Project ID: $DOKPLOY_PROJECT_ID"
        echo ""
        
        # 1. Project Info
        echo "## 📊 Project Details"
        echo "\`\`\`json"
        curl -s -X GET "$DOKPLOY_URL/api/project.one?projectId=$DOKPLOY_PROJECT_ID" \
            -H "Authorization: Bearer $DOKPLOY_API_TOKEN" | python3 -m json.tool || echo "{ \"error\": \"Failed to fetch project\" }"
        echo "\`\`\`"
        echo ""

        # 2. Application Info (Optional, only if APP_ID is set)
        if [ -n "$DOKPLOY_APP_ID" ]; then
            echo "## 🚀 Application Details"
            echo "\`\`\`json"
            curl -s -X GET "$DOKPLOY_URL/api/application.one?applicationId=$DOKPLOY_APP_ID" \
                -H "Authorization: Bearer $DOKPLOY_API_TOKEN" | python3 -m json.tool || echo "{ \"error\": \"Failed to fetch app\" }"
            echo "\`\`\`"
            echo ""
        fi

        # 3. Docker Containers (Filtered by Project)
        echo "## 🐳 Docker Containers"
        echo "\`\`\`json"
        # Обычно endpoint для контейнеров может отличаться, здесь примерный вызов
        # Если API Dokploy не дает списка контейнеров по проекту, можно убрать этот блок
        # или использовать generic endpoint
        echo "\`\`\`"

    } > "$DOKPLOY_FILE"

    # Создание Combined файла
    cat "$EXPORT_BASE/${VERSION}-${DATE}-${PROJECT_NAME}-app.txt" \
        "$EXPORT_BASE/${VERSION}-${DATE}-${PROJECT_NAME}-docs.txt" \
        "$DOKPLOY_FILE" > "$COMBINED_FILE"

    echo "✅ Dokploy export saved to: $DOKPLOY_FILE"
fi

# =============================================================================
# FINAL SUMMARY
# =============================================================================

echo ""
echo "✨ Generation Complete!"
echo "📂 Files:"
ls -lh "$EXPORT_BASE" | awk '{print $9, "(" $5 ")"}'
echo ""
