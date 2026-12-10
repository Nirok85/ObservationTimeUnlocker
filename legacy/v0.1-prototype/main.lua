local function SetObservationTimeToZero()
    -- Ищем GameMode
    local gameMode = FindFirstOf("BP_GameMode_cLeon_C")
    
    -- Проверяем, что объект существует и загружен в память (защита от nullptr)
    if gameMode and gameMode:IsValid() then
        print("[ObservationTimeUnlocker] Обнуляем ТОЛЬКО таймеры наблюдения...")
        
        -- Пытаемся изменить переменные, отвечающие за время ожидания/наблюдения
        --pcall(function() gameMode.StartWaitTime = 20 end)
        --pcall(function() gameMode.HunterWaitTime = 15 end)
        pcall(function() gameMode.ChickenHunterWait = 0 end)
        --pcall(function() gameMode.ChickenMainSearch = 5 end)
        
        print("[ObservationTimeUnlocker] Готово.")
    end
end

RegisterInitGameStatePostHook(function(GameState)
    print("[ObservationTimeUnlocker] Раунд загружается...")
    
    -- Ждем 3, 6 и 10 секунд, чтобы наверняка перебить настройки игры
    ExecuteWithDelay(3000, SetObservationTimeToZero)
    ExecuteWithDelay(6000, SetObservationTimeToZero)
    ExecuteWithDelay(10000, SetObservationTimeToZero)
end)