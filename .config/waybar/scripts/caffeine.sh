#!/usr/bin/bash
# Индикатор caffeine-режима для waybar (custom-модуль).
# Значок остаётся на месте, чтобы переключение не сдвигало соседние модули.

icon="<span font_family='Phosphor' size='13pt'></span>"
if ! systemctl --user is-active --quiet hypr-caffeine.service; then
    printf '{"text":"%s","class":"off","tooltip":"Автогашение экрана активно"}\n' "$icon"
else
    printf '{"text":"%s","class":"on","tooltip":"Caffeine: экран не гаснет"}\n' "$icon"
fi
