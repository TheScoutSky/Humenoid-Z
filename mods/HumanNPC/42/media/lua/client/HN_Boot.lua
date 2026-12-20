-- Early boot so Mod Options exist before the Options screen is built.
if isClient() or isServer() then return end
require 'HN/Settings'
