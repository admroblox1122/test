local AssetLoader = {}
AssetLoader.__index = AssetLoader

-- Cache to store loaded assets: [filePath] = rbxassetId
local assetCache = {}

function AssetLoader.new(config)
    local self = setmetatable({}, AssetLoader)
    self.basePath = config and config.basePath or ""
    self.githubPath = config and config.githubPath or nil -- URL raw github Anda (tanpa garis miring di akhir)
    self.fallbackAssetId = config and config.fallbackAssetId or "rbxassetid://8434771239"
    return self
end

-- Safely checks if a file exists (exploit environment helper)
local function fileExists(path)
    if isfile then
        local ok, exists = pcall(isfile, path)
        return ok and exists
    end
    return false
end

-- Safely downloads file from Github and saves it locally
local function downloadFromGithub(localPath, githubUrl)
    if writefile and game.HttpGet then
        -- Buat folder jika belum ada
        if makefolder then
            local folders = string.split(localPath, "/")
            local currentPath = ""
            for i = 1, #folders - 1 do
                currentPath = currentPath == "" and folders[i] or (currentPath .. "/" .. folders[i])
                if isfolder and not isfolder(currentPath) then
                    pcall(makefolder, currentPath)
                end
            end
        end
        -- Download dan simpan file
        local ok, content = pcall(function()
            return game:HttpGet(githubUrl)
        end)
        if ok and content and not content:find("404: Not Found") then
            local writeOk, err = pcall(writefile, localPath, content)
            return writeOk
        end
    end
    return false
end

-- Loads a single PNG image asset, utilizing caching and auto-download
-- Returns: rbxassetId (string)
function AssetLoader:Load(fileName)
    local path = self.basePath ~= "" and (self.basePath .. "/" .. fileName) or fileName
    
    -- Check memory cache
    if assetCache[path] then
        return assetCache[path]
    end
    
    -- Auto-download from GitHub if local file is missing
    if not fileExists(path) and self.githubPath then
        local fileUrl = self.githubPath .. "/" .. path
        downloadFromGithub(path, fileUrl)
    end
    
    -- Load asset depending on the environment
    local assetId
    if getcustomasset then
        if fileExists(path) then
            local ok, res = pcall(getcustomasset, path)
            if ok and res then
                assetId = res
            else
                warn("[AssetLoader] Failed to getcustomasset for: " .. tostring(path))
                assetId = self.fallbackAssetId
            end
        else
            warn("[AssetLoader] Local file not found: " .. tostring(path))
            assetId = self.fallbackAssetId
        end
    else
        -- Standard Roblox fallback
        warn("[AssetLoader] getcustomasset is not available. Falling back to: " .. tostring(self.fallbackAssetId))
        assetId = self.fallbackAssetId
    end
    
    -- Cache and return
    assetCache[path] = assetId
    return assetId
end

-- Loads an asset asynchronously and runs the callback when ready
function AssetLoader:LoadAsync(fileName, callback)
    task.spawn(function()
        local assetId = self:Load(fileName)
        if callback then
            local ok, err = pcall(callback, assetId)
            if not ok then
                warn("[AssetLoader] Callback error for file " .. tostring(fileName) .. ": " .. tostring(err))
            end
        end
    end)
end

-- Loads multiple assets simultaneously in parallel
function AssetLoader:LoadMultipleAsync(fileNames, callback)
    task.spawn(function()
        local results = {}
        local count = 0
        local total = #fileNames
        
        if total == 0 then
            if callback then callback(results) end
            return
        end
        
        for _, fileName in ipairs(fileNames) do
            self:LoadAsync(fileName, function(assetId)
                results[fileName] = assetId
                count = count + 1
                if count == total then
                    if callback then
                        pcall(callback, results)
                    end
                end
            end)
        end
    end)
end

-- Pre-caches an array of image files
function AssetLoader:Preload(fileNames, callback)
    self:LoadMultipleAsync(fileNames, function(results)
        if callback then
            pcall(callback)
        end
    end)
end

-- Helper to apply a loaded asset to an ImageLabel or ImageButton
function AssetLoader:ApplyTo(instance, fileName, property)
    property = property or "Image"
    self:LoadAsync(fileName, function(assetId)
        pcall(function()
            instance[property] = assetId
        end)
    end)
end

-- Clears the in-memory asset cache
function AssetLoader:ClearCache()
    table.clear(assetCache)
end

return AssetLoader
