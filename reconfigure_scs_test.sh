#!/bin/bash

# Скрипт тестирования для reconfigure_scs.sh
# В случае ошибок возвращает код отличный от 0

# Цвета для вывода
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Функции для цветного вывода
print_error() {
    echo -e "${RED}[ОШИБКА]${NC} $1"
}

print_success() {
    echo -e "${GREEN}[УСПЕХ]${NC} $1"
}

print_info() {
    echo -e "${YELLOW}[ИНФО]${NC} $1"
}

# Проверка наличия тестируемого скрипта
if [ ! -f "reconfigure_scs.sh" ]; then
    print_error "Скрипт reconfigure_scs.sh не найден"
    exit 1
fi

# Проверка наличия jq для работы с JSON
if ! command -v jq &> /dev/null; then
    print_error "jq не установлен. Установите: sudo apt install jq"
    exit 1
fi

# 1. Сгенерировать файлы конфигурации со значениями по умолчанию
print_info "1. Генерация файлов конфигурации со значениями по умолчанию..."

# Создаем system_nodes.json
cat > system_nodes.json << 'EOF'
{
  "nodes": [
    {
      "id": "scs_svv_c",
      "ei_plugin": {
        "settings": "tcp://127.0.0.1:5561"
      }
    },
    {
      "id": "scs_svv_md",
      "ei_plugin": {
        "settings": "tcp://127.0.0.1:5561"
      }
    },
    {
      "id": "scs_svv_dc",
      "ei_plugin": {
        "settings": "tcp://127.0.0.1:5561"
      }
    }
  ]
}
EOF

# Создаем scs_settings.json
cat > scs_settings.json << 'EOF'
{
  "system": {
    "node": "default_node",
    "node_id": 999
  }
}
EOF

# Создаем scs_interface_settings.json
cat > scs_interface_settings.json << 'EOF'
{
  "system": {
    "node": "default_node"
  },
  "interface": {
    "scs_manager": {
      "plugin_settings_ans": "tcp://127.0.0.1:5561",
      "plugin_settings_req": "tcp://127.0.0.1:5561"
    }
  }
}
EOF

print_success "Файлы конфигурации созданы"

# 2. Проверять наличие в файлах конфигурации значений по умолчанию
print_info "2. Проверка значений по умолчанию в конфигурационных файлах..."

# Проверка system_nodes.json
if ! jq -e '.nodes[] | select(.id == "scs_svv_c") | .ei_plugin.settings == "tcp://127.0.0.1:5561"' system_nodes.json > /dev/null; then
    print_error "system_nodes.json не содержит ожидаемых значений по умолчанию"
    exit 1
fi

# Проверка scs_settings.json
if ! jq -e '.system.node == "default_node" and .system.node_id == 999' scs_settings.json > /dev/null; then
    print_error "scs_settings.json не содержит ожидаемых значений по умолчанию"
    exit 1
fi

# Проверка scs_interface_settings.json
if ! jq -e '.system.node == "default_node" and .interface.scs_manager.plugin_settings_ans == "tcp://127.0.0.1:5561" and .interface.scs_manager.plugin_settings_req == "tcp://127.0.0.1:5561"' scs_interface_settings.json > /dev/null; then
    print_error "scs_interface_settings.json не содержит ожидаемых значений по умолчанию"
    exit 1
fi

print_success "Значения по умолчанию присутствуют во всех файлах"

# 3. Сгенерировать файл настроек со значениями на замену
print_info "3. Генерация файла настроек scs_reconfiguration.ini..."

cat > scs_reconfiguration.ini << 'EOF'
# ip адреса узлов:
scs_svv_c=10.48.11.113
scs_svv_dc=10.48.11.115
scs_svv_md=10.48.11.222

# свой узел:
self_node_key=scs_svv_dc
self_node_code=0
EOF

print_success "Файл настроек создан"

# 4. Запустить скрипт reconfigure_scs.sh
print_info "4. Запуск скрипта reconfigure_scs.sh..."

# Даем права на выполнение если нужно
chmod +x reconfigure_scs.sh

# Запускаем скрипт
if ! ./reconfigure_scs.sh; then
    print_error "Скрипт reconfigure_scs.sh завершился с ошибкой"
    exit 1
fi

print_success "Скрипт reconfigure_scs.sh выполнен успешно"

# 5. Проверять наличие в файлах конфигурации значений из файла настроек
print_info "5. Проверка обновленных значений в конфигурационных файлах..."

# Проверка system_nodes.json
print_info "Проверка system_nodes.json..."

if ! jq -e '.nodes[] | select(.id == "scs_svv_c") | .ei_plugin.settings == "tcp://10.48.11.113:5561"' system_nodes.json > /dev/null; then
    print_error "system_nodes.json: узел scs_svv_c не обновлен"
    exit 1
fi
print_success "  Узел scs_svv_c обновлен"

if ! jq -e '.nodes[] | select(.id == "scs_svv_dc") | .ei_plugin.settings == "tcp://10.48.11.115:5561"' system_nodes.json > /dev/null; then
    print_error "system_nodes.json: узел scs_svv_dc не обновлен"
    exit 1
fi
print_success "  Узел scs_svv_dc обновлен"

if ! jq -e '.nodes[] | select(.id == "scs_svv_md") | .ei_plugin.settings == "tcp://10.48.11.222:5561"' system_nodes.json > /dev/null; then
    print_error "system_nodes.json: узел scs_svv_md не обновлен"
    exit 1
fi
print_success "  Узел scs_svv_md обновлен"

# Проверка scs_settings.json
print_info "Проверка scs_settings.json..."

if ! jq -e '.system.node == "scs_svv_dc"' scs_settings.json > /dev/null; then
    print_error "scs_settings.json: поле node не обновлено"
    exit 1
fi
print_success "  Поле node обновлено"

if ! jq -e '.system.node_id == 0' scs_settings.json > /dev/null; then
    print_error "scs_settings.json: поле node_id не обновлено"
    exit 1
fi
print_success "  Поле node_id обновлено"

# Проверка scs_interface_settings.json
print_info "Проверка scs_interface_settings.json..."

if ! jq -e '.system.node == "scs_svv_dc"' scs_interface_settings.json > /dev/null; then
    print_error "scs_interface_settings.json: поле node не обновлено"
    exit 1
fi
print_success "  Поле node обновлено"

if ! jq -e '.interface.scs_manager.plugin_settings_ans == "tcp://10.48.11.115:5561"' scs_interface_settings.json > /dev/null; then
    print_error "scs_interface_settings.json: поле plugin_settings_ans не обновлено"
    exit 1
fi
print_success "  Поле plugin_settings_ans обновлено"

if ! jq -e '.interface.scs_manager.plugin_settings_req == "tcp://10.48.11.115:5561"' scs_interface_settings.json > /dev/null; then
    print_error "scs_interface_settings.json: поле plugin_settings_req не обновлено"
    exit 1
fi
print_success "  Поле plugin_settings_req обновлено"

# Проверка наличия backup файлов
print_info "Проверка наличия backup файлов..."

backup_files=("system_nodes.json_last" "scs_settings.json_last" "scs_interface_settings.json_last")

for backup_file in "${backup_files[@]}"; do
    if [ ! -f "$backup_file" ]; then
        print_error "Backup файл $backup_file не создан"
        exit 1
    fi
    print_success "  Backup файл $backup_file существует"
done

# Финальный успех
echo -e "\n${GREEN}============================================${NC}"
print_success "Все тесты пройдены успешно!"
print_success "Скрипт reconfigure_scs.sh работает корректно"
echo -e "${GREEN}============================================${NC}"

# Уборка тестовых файлов (опционально)
print_info "Очистка тестовых файлов..."
rm -f system_nodes.json scs_settings.json scs_interface_settings.json scs_reconfiguration.ini
rm -f system_nodes.json_last scs_settings.json_last scs_interface_settings.json_last

print_success "Тестовые файлы удалены"

exit 0