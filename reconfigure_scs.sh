#!/bin/bash
CONFIG_FILE="scs_reconfiguration.ini"

# Обработка ошибок
set -e
set -u

# Глобальные переменные
declare -A C_NODES

# Глобальные переменные
SELF_NODE_KEY=""
SELF_NODE_CODE=""
SELF_NODE_IP=""


main() {
    echo "${PWD}"

    echo "Проверка файла настроек"
    if ! check_config_file; then
        echo "Ошибка: Не удалось обработать конфигурационный файл"
        return 1
    fi
    
    echo -e "Файл найден & доступен для чтения"
    echo "________________________"
    echo "Чтение настроек"
    
    if ! parse_and_validate_config; then
        echo "Ошибка: Не удалось обработать конфигурационный файл"
        return 1
    fi
    
    
    echo -e "\n________________________"
    echo "Настройки выполнены"
    echo "Ключ своего узла: ${SELF_NODE_KEY}"
    echo "Код своего узла: ${SELF_NODE_CODE}"
    echo "IP своего узла: ${SELF_NODE_IP}"
    
    # Редактируем system_nodes.json
    if ! edit_system_nodes_json; then
        echo "Ошибка: Не удалось отредактировать system_nodes.json"
        return 1
    fi
    
    # Редактируем scs_settings.json
    if ! edit_scs_settings_json; then
        echo "Ошибка: Не удалось отредактировать scs_settings.json"
        return 1
    fi
    
    #  Редактируем scs_interface_settings.json
    if ! edit_scs_interface_settings_json; then
         echo "Ошибка: Не удалось отредактировать scs_interface_settings.json"
         return 1
     fi
    
    echo -e "\n========================================="
    echo "Все конфигурационные файлы успешно обновлены!"
    echo "========================================="
    
    return 0
}


# Функция создания/перезаписи временного backup 
# Если файл уже существует - он будет перезаписан
create_last_backup() {
    local original_file="$1"
    local base_name="${original_file%.*}"  # Убираем расширение
    local extension="${original_file##*.}" # Получаем расширение
    local backup_file="${base_name}_last.${extension}"
    
    #  Существует ли оригинальный файл
    if [ ! -f "$original_file" ]; then
        echo "    Ошибка: Оригинальный файл '$original_file' не найден для создания backup"
        return 1
    fi
    
    # Копируем/перезаписываем файл
    cp -f "$original_file" "$backup_file"
    
    echo "    Создан/обновлен временный backup: $backup_file"
    return 0
}

# Функция проверки формата IP (оптимизированная)
check_ip_format() { 
    if [ $# -eq 0 ]; then
        echo "Ошибка: функция check_ip_format вызвана без аргументов"
        return 1
    fi
    
    local ip="$1"  

    # Проверка на пустое значение
    if [ -z "$ip" ]; then
        echo "Ошибка: IP адрес не может быть пустым"
        return 1
    fi

    # Проверка на формат n.n.n.n
    if [[ ! "$ip" =~ ^[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}$ ]]; then  
        echo "Ошибка: IP адрес '$ip' имеет некорректный формат. Ожидается формат n.n.n.n"
        return 1
    fi

    # Проверка всех октетов
    IFS="." read -r a b c d <<< "${ip}"
    
    for octet in "$a" "$b" "$c" "$d"; do
        # Проверка что октет является числом
        if ! [[ "$octet" =~ ^[0-9]+$ ]]; then
            echo "Ошибка: IP адрес '$ip' содержит нечисловые символы"
            return 1
        fi
        
        # Проверка лидирующих нулей (если октет > 99)
        if [ "$octet" -gt 99 ] && [[ "${octet:0:1}" = "0" ]]; then
            echo "Ошибка: IP адрес '$ip' имеет лидирующие нули"
            return 1
        fi
        
        # Проверка диапазона значений (0-255)
        if [ "$octet" -lt 0 ] || [ "$octet" -gt 255 ]; then
            echo "Ошибка: IP адрес '$ip' имеет некорректный октет ($octet). Допустимый диапазон: 0-255"
            return 1
        fi
    done

    return 0
}


check_config_file() {
    echo -e "\n========================================="
    echo "check_config_file"
    echo "========================================="

    # Проверка наличия Файла конфигурации
    if [ ! -f "${CONFIG_FILE}" ]; then
        echo "Файл ${CONFIG_FILE} не найден"
        return 1
    fi

    # Проверка доступа к чтению
    if [ ! -r "${CONFIG_FILE}" ]; then
        echo "Ошибка получения доступа к файлу"
        return 1
    fi
    
    # Проверка что файл не пустой
    if [ ! -s "${CONFIG_FILE}" ]; then
        echo "Файл ${CONFIG_FILE} пустой"
        return 1
    fi
    
    return 0
}

# Объединенная функция парсинга и валидации
parse_and_validate_config() {

	echo -e "\n\n========================================="
    echo "parse_and_validate_config"
    echo "========================================="
    
    # Сброс массивов
    unset C_NODES
    declare -gA C_NODES
    
    # Временные переменные для валидации
    declare -A processed_keys
    local line_number=0
    local parse_errors=0
    local found_self_node_key=0
    local found_self_node_code=0
    local self_key_value=""
    
    echo "Чтение и валидация конфигурационного файла:"
    
    while IFS="=" read -r key value; do 
        line_number=$((line_number + 1))
        
        # Убираем пробелы
        key=$(echo "$key" | xargs)
        value=$(echo "$value" | xargs)
        
        # Пропускаем пустые строки и комментарии
        if [[ -z "$key" ]] || [[ "$key" == \#* ]]; then
            continue
        fi
        
        # Проверяем формат строки (ключ=значение)
        if [[ ! "$key" =~ ^[a-zA-Z0-9_]+$ ]] || [[ -z "$value" ]]; then
            echo "  [Строка $line_number] Ошибка: Неправильный формат строки: '$key=$value'"
            parse_errors=$((parse_errors + 1))
            continue
        fi
        
        # Обработка scs узлов
        if [[ "$key" =~ ^scs_ ]]; then 
            echo "  [Строка $line_number] Найден узел: $key = $value"
            
            # Проверка на дубликат ключа
            if [[ -n "${processed_keys[$key]+exists}" ]]; then
                echo "    Ошибка: Дубликат ключа '$key' (уже был в строке ${processed_keys[$key]})"
                parse_errors=$((parse_errors + 1))
                continue
            fi
            
            # Сохраняем номер строки для этого ключа
            processed_keys["$key"]="$line_number"
            
            # Валидация IP адреса
            if check_ip_format "$value"; then
                C_NODES["$key"]="$value"
                echo "    IP корректен"
            else
                echo "    Ошибка: Некорректный IP адрес"
                parse_errors=$((parse_errors + 1))
            fi
            
        # Обработка self_node_key
        elif [[ "$key" == "self_node_key" ]]; then
            found_self_node_key=1
            SELF_NODE_KEY="$value"
            self_key_value="$value"
            echo "  [Строка $line_number] Найден self_node_key: $value"
            
        # Обработка self_node_code
        elif [[ "$key" == "self_node_code" ]]; then
            found_self_node_code=1
            SELF_NODE_CODE="$value"
            echo "  [Строка $line_number] Найден self_node_code: $value"
            
        # Обработка других параметров
        else
            echo "  [Строка $line_number] Дополнительный параметр: $key = $value"
        fi
    done < "$CONFIG_FILE"
    
    # Вывод статистики
    echo ""
    echo "Статистика обработки:"
    echo "  Всего строк обработано: $line_number"
    echo "  Найдено scs узлов: ${#C_NODES[@]}"
    echo "  Ошибок парсинга: $parse_errors"
    
    # Проверяем наличие обязательных параметров
    local validation_errors=0
    
    if [ $found_self_node_key -eq 0 ]; then
        echo "  Ошибка: Не найден параметр self_node_key"
        validation_errors=$((validation_errors + 1))
    fi
    
    if [ $found_self_node_code -eq 0 ]; then
        echo "  Ошибка: Не найден параметр self_node_code"
        validation_errors=$((validation_errors + 1))
    fi
    
    # Проверка что self_node_key существует как узел
    if [ -n "$self_key_value" ] && [ -z "${C_NODES[$self_key_value]+exists}" ]; then
        echo "  Ошибка: Узел '$self_key_value' (self_node_key) не найден в списке узлов"
        validation_errors=$((validation_errors + 1))
    fi
    
    # Получение IP своего узла
    if [ -n "$self_key_value" ] && [ -n "${C_NODES[$self_key_value]+exists}" ]; then
        SELF_NODE_IP="${C_NODES[$self_key_value]}"
        echo "  Найден self_node_ip: $SELF_NODE_IP"
    else
        SELF_NODE_IP=""
        echo "  Ошибка: Не удалось определить IP адрес своего узла"
        validation_errors=$((validation_errors + 1))
    fi
    
    # Проверяем, есть ли узлы
    if [ ${#C_NODES[@]} -eq 0 ]; then
        echo ""
        echo "ВНИМАНИЕ: Не найдено корректных scs узлов в конфигурационном файле!"
    else
        echo ""
        echo "Список всех узлов из конфига:"
        for node_key in "${!C_NODES[@]}"; do
            echo "  $node_key: ${C_NODES[$node_key]}"
        done
    fi
    
    # Проверяем общее количество ошибок
    local total_errors=$((parse_errors + validation_errors))
    
    if [ $total_errors -gt 0 ]; then
        echo ""
        echo "Ошибка: Обнаружены ошибки при обработке конфигурационного файла"
        echo "  Ошибок парсинга: $parse_errors"
        echo "  Ошибок валидации: $validation_errors"
        return 1
    fi
    
    echo ""
    echo "Конфигурационный файл успешно обработан"
    return 0
}

edit_system_nodes_json() {
	echo -e "\n========================================="
    echo "edit_system_nodes_json"
    echo "========================================="
    
    local json_file="system_nodes.json"
    
    # Проверка файла
    if [ ! -f "$json_file" ]; then
        echo "Ошибка: Файл $json_file не найден"
        return 1
    fi
    
    # Проверка что словарь узлов не пустой
    if [ ${#C_NODES[@]} -eq 0 ]; then
        echo "Ошибка: Словарь узлов пуст"
        return 1
    fi
    
    echo "  Обновление IP адресов узлов на основе конфигурации:"
    
    # Создаем временный файл для редактирования
    local temp_file="${json_file}.tmp"
    cp "$json_file" "$temp_file"
    local updated_count=0
    
    # Для каждого узла в словаре C_NODES
    for node_id in "${!C_NODES[@]}"; do
        local new_ip="${C_NODES[$node_id]}"
        
        echo -e "\n    Обработка узла '$node_id' -> IP: $new_ip"
        
        # Проверяем существует ли узел в JSON
        if ! jq -e ".nodes[] | select(.id == \"$node_id\")" "$temp_file" > /dev/null 2>&1; then
            echo "      Ошибка: Узел '$node_id' не найден в JSON"
            rm -f "$temp_file" 2>/dev/null
            return 1
        fi
        
        echo "      Узел найден в JSON"
        
        # Получаем текущие настройки settings для этого узла
        local current_settings=$(jq -r ".nodes[] | select(.id == \"$node_id\") | .ei_plugin.settings" "$temp_file" 2>/dev/null)
        
        if [ -z "$current_settings" ] || [ "$current_settings" = "null" ]; then
            echo "      Ошибка: Не найден settings для узла '$node_id'"
            rm -f "$temp_file" 2>/dev/null
            return 1
        fi
        
        echo "      Текущие settings: $current_settings"
        
        # ПРОВЕРКА: Должен начинаться с tcp://
        if [[ ! "$current_settings" =~ ^tcp:// ]]; then
            echo "      Ошибка: settings не начинается с 'tcp://'"
            echo "      settings должен быть формата: tcp://IP:PORT"
            rm -f "$temp_file" 2>/dev/null
            return 1
        fi
        
        # ПРОВЕРКА: Должен содержать порт
        if [[ ! "$current_settings" =~ :[0-9]+$ ]]; then
            echo "      Ошибка: не найден порт в settings"
            rm -f "$temp_file" 2>/dev/null
            return 1
        fi
        
        # Извлекаем порт из текущих settings (после последнего :)
        local current_port="${current_settings##*:}"
        
        # ПРОВЕРКА порта (должен быть числом от 1 до 65535)
        if ! [[ "$current_port" =~ ^[0-9]+$ ]]; then
            echo "      Ошибка: порт '$current_port' не является числом"
            rm -f "$temp_file" 2>/dev/null
            return 1
        fi
        
        if [ "$current_port" -lt 1 ] || [ "$current_port" -gt 65535 ]; then
            echo "      Ошибка: порт '$current_port' вне диапазона 1-65535"
            rm -f "$temp_file" 2>/dev/null
            return 1
        fi
        
        echo "      Порт: $current_port (корректный)"
        
        # Формируем новые settings с новым IP и старым портом
        local new_settings="tcp://${new_ip}:${current_port}"
        echo "      Новые settings: $new_settings"
        
        # Обновляем settings для этого узла в JSON
        if jq --arg node_id "$node_id" \
              --arg new_settings "$new_settings" \
              '(.nodes[] | select(.id == $node_id) | .ei_plugin.settings) = $new_settings' \
              "$temp_file" > "${temp_file}.new" 2>/dev/null; then
            
            mv "${temp_file}.new" "$temp_file"
            updated_count=$((updated_count + 1))
            echo "      Обновлено"
        else
            echo "      Ошибка: Не удалось обновить узел '$node_id'"
            rm -f "$temp_file" "${temp_file}.new" 2>/dev/null
            return 1
        fi
    done
    
    # Итоги
    echo -e "\n  Итоги обновления:"
    echo "    Всего узлов в конфиге: ${#C_NODES[@]}"
    echo "    Успешно обновлено: $updated_count"
    
    # Если были обновления, применяем изменения
    if [ $updated_count -gt 0 ]; then
        # Создаем временный backup файл с суффиксом _last
        if ! create_last_backup "$json_file"; then
            echo "    ПРЕДУПРЕЖДЕНИЕ: Не удалось создать временный backup"
        fi
        
        # Применяем изменения к основному файлу
        mv "$temp_file" "$json_file"
        echo "    Изменения применены к файлу $json_file"
        
        # Удаляем временные файлы (если остались)
        rm -f "${temp_file}.new" 2>/dev/null
        return 0
    else
        echo "    Нет изменений для применения"
        rm -f "$temp_file" "${temp_file}.new" 2>/dev/null
        return 1
    fi
}

# Функция редактирования scs_settings.json
edit_scs_settings_json() {
	echo -e "\n========================================="
    echo "edit_scs_settings_json"
    echo "========================================="
    
    local json_file="scs_settings.json"
    
    # Проверка файла
    if [ ! -f "$json_file" ]; then
        echo "Ошибка: Файл $json_file не найден"
        return 1
    fi
    
    # Создаем временный backup файл с суффиксом _last
    create_last_backup "$json_file"
    
    # Создаем временный файл для редактирования
    local temp_file="${json_file}.tmp"
    cp "$json_file" "$temp_file"
    
    # 1. Обновляем поле system.node
    echo "  Обновление поля system.node на '$SELF_NODE_KEY'..."
    sed -i "s/\"node\": \"[^\"]*\"/\"node\": \"$SELF_NODE_KEY\"/" "$temp_file"
    
    # 2. Обновляем поле system.node_id
    echo "  Обновление поля system.node_id на '$SELF_NODE_CODE'..."
    sed -i "s/\"node_id\": [0-9]*/\"node_id\": $SELF_NODE_CODE/" "$temp_file"
    
    # Применяем изменения
    mv "$temp_file" "$json_file"
    
    # Удаляем временный файл
    rm -f "$temp_file" 2>/dev/null
    
    # Выводим результаты
    echo -e "\n  Успешно обновлено:"
    echo "    system.node = $SELF_NODE_KEY"
    echo "    system.node_id = $SELF_NODE_CODE"
    
    return 0
}

# Функция редактирования scs_interface_settings.json
edit_scs_interface_settings_json() {
    echo -e "\n========================================="
    echo "edit_scs_interface_settings_json"
    echo "========================================="
    
    local json_file="scs_interface_settings.json"
    
    # Проверка файла
    if [ ! -f "$json_file" ]; then
        echo "Ошибка: Файл $json_file не найден"
        return 1
    fi
    
    # Проверка что IP своего узла определен
    if [ -z "$SELF_NODE_IP" ]; then
        echo "Ошибка: Не определен SELF_NODE_IP"
        return 1
    fi
    
    echo "  Обновление IP адреса своего узла ($SELF_NODE_IP) и ключа узла ($SELF_NODE_KEY):"
    
    # Создаем временный backup файл с суффиксом _last
    create_last_backup "$json_file"
    
    # Создаем временный файл для редактирования
    local temp_file="${json_file}.tmp"
    cp "$json_file" "$temp_file"
    
    # 1. Обновляем поле system.node
    echo "  Обновление поля system.node на '$SELF_NODE_KEY'..."
    sed -i "s/\"node\": \"[^\"]*\"/\"node\": \"$SELF_NODE_KEY\"/" "$temp_file"
    
    # 2. Обновляем plugin_settings_ans
    echo "  Обновление поля plugin_settings_ans..."
    sed -i "s/\"plugin_settings_ans\": \"tcp:\/\/[0-9.]\+:[0-9]\+\"/\"plugin_settings_ans\": \"tcp:\/\/${SELF_NODE_IP}:5561\"/" "$temp_file"
    
    # 3. Обновляем plugin_settings_req
    echo "  Обновление поля plugin_settings_req..."
    sed -i "s/\"plugin_settings_req\": \"tcp:\/\/[0-9.]\+:[0-9]\+\"/\"plugin_settings_req\": \"tcp:\/\/${SELF_NODE_IP}:5561\"/" "$temp_file"
    
    # Применяем изменения
    mv "$temp_file" "$json_file"
    
    # Удаляем временный файл (на всякий случай)
    rm -f "$temp_file" 2>/dev/null
    
    echo -e "\n  Успешно обновлено:"
    echo "    system.node = $SELF_NODE_KEY"
    echo "    plugin_settings_ans = tcp://${SELF_NODE_IP}:5561"
    echo "    plugin_settings_req = tcp://${SELF_NODE_IP}:5561"
    
    return 0
}


# Вызов основной функции
main