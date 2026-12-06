@echo off
chcp 65001 > nul
:: 65001 - UTF-8

set "LOCAL_VERSION=2.0.0"
set "STRATEGY_FILE=%~dp0general (ALT11).bat"
set "SRVCNAME=zapret"

:: ---- Требуются права администратора ----
if "%~1"=="admin" goto admin_run
fltmc >nul 2>&1
if not errorlevel 1 goto admin_run

call :check_extracted
echo.
echo Для управления службой нужны права администратора.
echo Сейчас появится окно UAC - нажмите "Да" (оно может быть за этим окном).
echo.
echo Если окно UAC не появилось - закройте это окно и запустите service.bat
echo   ПРАВОЙ КНОПКОЙ МЫШИ - "Запуск от имени администратора".
echo.
powershell -NoProfile -Command "Start-Process 'cmd.exe' -ArgumentList '/c \"\"%~f0\" admin\"' -Verb RunAs"
if errorlevel 1 (
    echo.
    echo [ВНИМАНИЕ] Автоматически повысить права не удалось - возможно, запрос UAC отклонён
    echo или заблокирован антивирусом. Запустите service.bat правой кнопкой мыши -
    echo "Запуск от имени администратора".
    pause
)
exit /b

:admin_run
echo Started with admin rights
setlocal EnableDelayedExpansion
title ZAPRET SERVICE MANAGER v!LOCAL_VERSION!
cd /d "%~dp0"
set QUOTE="

:menu
cls
call :get_service_state
echo.
echo   ZAPRET SERVICE MANAGER v!LOCAL_VERSION!
echo   Стратегия: general (ALT11).bat
echo   ----------------------------------------
echo   Служба "zapret": !ServiceState!
echo.
if /i "!ServiceState!"=="NOT_INSTALLED" (
    echo      1. Установить службу - запуск при включении ПК
) else (
    echo      1. Переустановить службу - запуск при включении ПК
)
echo      2. Остановить и удалить службу
echo      3. Показать статус службы
echo.
echo      0. Выход
echo.
echo   ----------------------------------------
echo.

set "menu_choice=0"
set /p "menu_choice=   Выберите пункт (0-3, по умолчанию 0): "
if "!menu_choice!"=="" set "menu_choice=0"
if "!menu_choice!"=="1" goto service_install
if "!menu_choice!"=="2" goto service_remove
if "!menu_choice!"=="3" goto service_status
if "!menu_choice!"=="0" exit /b
goto menu


:: ОПРЕДЕЛЕНИЕ СОСТОЯНИЯ СЛУЖБЫ ===========
:get_service_state
set "ServiceState=NOT_INSTALLED"
for /f "tokens=3 delims=: " %%A in ('sc query "%SRVCNAME%" 2^>nul ^| findstr /i "STATE"') do set "ServiceState=%%A"
set "ServiceState=!ServiceState: =!"
exit /b


:: УСТАНОВКА ===========================
:service_install
cls
set "BIN_PATH=%~dp0bin\"
call :load_user_lists

echo Останавливаю работающие обходы...
taskkill /IM winws.exe /IM winws2.exe /F >nul 2>&1

echo Останавливаю и удаляю старую службу (если была)...
call :remove_service
call :cleanup_windivert
call :tcp_enable

echo Читаю командную строку winws2 из "general (ALT11).bat"...
call :build_args
if errorlevel 1 (
    echo.
    echo [ОШИБКА] Не удалось прочитать winws2-команду из "!STRATEGY_FILE!".
    echo Скрипт winws2 в стратегии должен начинаться с "start ... winws2.exe".
    pause
    goto menu
)

echo Создаю службу zapret...
sc create %SRVCNAME% binPath= "\"!BIN_PATH!winws2.exe\" !ARGS!" DisplayName= "zapret" start= auto
if errorlevel 1 (
    echo Первая попытка не удалась - жду освобождения имени и пробую ещё раз...
    timeout /t 3 /nobreak >nul 2>&1
    sc create %SRVCNAME% binPath= "\"!BIN_PATH!winws2.exe\" !ARGS!" DisplayName= "zapret" start= auto
    if errorlevel 1 (
        echo.
        echo [ОШИБКА] Не удалось создать службу zapret. Смотрите сообщение sc выше.
        echo Если ошибка 1072/1073 - перезагрузите систему и попробуйте снова.
        pause
        goto menu
    )
)
sc description %SRVCNAME% "Zapret DPI bypass (general ALT11)" >nul 2>&1
reg add "HKLM\System\CurrentControlSet\Services\%SRVCNAME%" /v zapret-discord-youtube /t REG_SZ /d "general (ALT11).bat" /f >nul 2>&1

echo Запускаю службу...
sc start %SRVCNAME%
call :wait_running

echo.
call :show_status
pause
goto menu


:: УДАЛЕНИЕ ============================
:service_remove
cls
echo Останавливаю и удаляю службу zapret...
call :remove_service
call :cleanup_windivert
echo.
echo Готово: служба zapret удалена, автозапуск отключён.
echo Обход теперь запускается только вручную: general (ALT11).bat
pause
goto menu


:: СТАТУС ==============================
:service_status
cls
call :show_status
tasklist /FI "IMAGENAME eq winws2.exe" 2>nul | find /i "winws2.exe" >nul 2>&1
if errorlevel 1 (
    echo Процесс winws2.exe не запущен.
) else (
    echo Процесс winws2.exe запущен.
)
pause
goto menu


:: ВСПОМОГАТЕЛЬНЫЕ =====================

:remove_service
sc query "%SRVCNAME%" >nul 2>&1
if errorlevel 1 exit /b

net stop "%SRVCNAME%" >nul 2>&1
set /a _w=0
:remove_wait_stop
set "_st="
for /f "tokens=3 delims=: " %%A in ('sc query "%SRVCNAME%" 2^>nul ^| findstr /i "STATE"') do set "_st=%%A"
set "_st=!_st: =!"
if /i "!_st!"=="STOPPED" goto remove_do_delete
set /a _w+=1
if !_w! GEQ 15 goto remove_do_delete
timeout /t 1 /nobreak >nul 2>&1
goto remove_wait_stop

:remove_do_delete
sc delete "%SRVCNAME%" >nul 2>&1
set /a _w=0
:remove_wait_delete
sc query "%SRVCNAME%" >nul 2>&1
if errorlevel 1 exit /b
set /a _w+=1
if !_w! GEQ 15 exit /b
timeout /t 1 /nobreak >nul 2>&1
goto remove_wait_delete


:cleanup_windivert
net stop WinDivert >nul 2>&1
sc delete WinDivert >nul 2>&1
net stop WinDivert14 >nul 2>&1
sc delete WinDivert14 >nul 2>&1
exit /b


:tcp_enable
chcp 437 > nul
netsh interface tcp show global | findstr /i "timestamps" | findstr /i "enabled" > nul || netsh interface tcp set global timestamps=enabled > nul 2>&1
chcp 65001 > nul
exit /b


:wait_running
set /a _w=0
:wait_running_loop
set "_st="
for /f "tokens=3 delims=: " %%A in ('sc query "%SRVCNAME%" 2^>nul ^| findstr /i "STATE"') do set "_st=%%A"
set "_st=!_st: =!"
if /i "!_st!"=="RUNNING" exit /b
set /a _w+=1
if !_w! GEQ 10 (
    echo [ВНИМАНИЕ] Служба не перешла в RUNNING за 10 секунд. Проверьте статус.
    exit /b 1
)
timeout /t 1 /nobreak >nul 2>&1
goto wait_running_loop


:show_status
call :get_service_state
echo.
if /i "!ServiceState!"=="RUNNING" (
    echo [OK] Служба zapret установлена и работает. Автозапуск включён.
) else if /i "!ServiceState!"=="STOPPED" (
    echo [ВНИМАНИЕ] Служба zapret установлена, но ОСТАНОВЛЕНА.
    echo     Попробуйте: sc start zapret   или переустановите через пункт 1.
) else if /i "!ServiceState!"=="NOT_INSTALLED" (
    echo [ВНИМАНИЕ] Служба zapret НЕ установлена.
) else (
    echo [ВНИМАНИЕ] Служба zapret в состоянии: !ServiceState!
)
exit /b


:: ПАРСЕР КОМАНДНОЙ СТРОКИ (как в оригинальном service.bat) ====
:build_args
set "YoutubeWSOptions=--wf-tcp-empty=1 --ipcache-hostname=1 --lua-init=@"..\lua\wssize-compensate.lua" --lua-init=@"..\lua\wssize-retry.lua""
set "YoutubeWSProfile=--name=GooglevideoWS --filter-tcp=443 --hostlist-domains=googlevideo.com --payload=all --in-range=-s1 --lua-desync=wssize_first_retry --lua-desync=wssize_compensate --in-range=x --lua-desync=wssize:wsize=1:scale=1 --payload=tls_client_hello --lua-desync=multidisorder:pos=1,midsld-1:ip_id=zero --new"
set "GameFilter=12"
set "GameFilterTCP=12"
set "GameFilterUDP=12"
set "args=--chdir"
set "capture=0"

for /f "usebackq tokens=*" %%a in ("!STRATEGY_FILE!") do (
    set "line=%%a"
    if !capture!==0 if /i "!line:~0,6!"=="start " (
        set "tail=!line:*winws2.exe"=!"
        if not "!tail!"=="!line!" (
            set "line=!tail!"
            set "capture=1"
        )
    )

    if !capture!==1 (
        if "!line:~-1!"=="^" (
            set "line=!line:~0,-1!"
        ) else (
            set "capture=2"
        )
        if "!line:~0,1!"==" " set "line=!line:~1!"
        if "!line:~-1!"==" " set "line=!line:~0,-1!"

        set "line=!line:%%BIN%%=.\!"
        set "line=!line:%%LISTS%%=..\lists\!"
        set "line=!line:%%LUA%%=..\lua\!"
        set "line=!line:%%GameFilter%%=%GameFilter%!"
        set "line=!line:%%GameFilterTCP%%=%GameFilterTCP%!"
        set "line=!line:%%GameFilterUDP%%=%GameFilterUDP%!"
        set "line=!line:%%YoutubeWSOptions%%=%YoutubeWSOptions%!"
        set "line=!line:%%YoutubeWSProfile%%=%YoutubeWSProfile%!"
        set "args=!args! !line!"
    )
)

set "ARGS=!args:%QUOTE%=\%QUOTE%!"
if not "!capture!"=="2" exit /b 1
exit /b 0


:load_user_lists
set "LISTS_PATH=%~dp0lists\"
if not exist "%LISTS_PATH%list-general-user.txt" (
    echo # Never leave this file empty>"%LISTS_PATH%list-general-user.txt"
    echo domain.example.abc>>"%LISTS_PATH%list-general-user.txt"
)
if not exist "%LISTS_PATH%list-exclude-user.txt" (
    echo domain.example.abc>"%LISTS_PATH%list-exclude-user.txt"
)
exit /b


:check_extracted
if not exist "%~dp0bin\" (
    echo Zapret must be extracted from archive first or bin folder not found
    pause
    exit /b 1
)
if not exist "%~dp0bin\*.sys" (
    echo.
    echo [ВНИМАНИЕ] В папке bin нет драйвера .sys - WinDivert64.sys - обход работать не будет!
    echo Скорее всего, антивирус удалил драйвер. Распакуйте архив заново и добавьте
    echo папку с zapret в исключения антивируса.
    pause
    exit /b 1
)
exit /b 0
