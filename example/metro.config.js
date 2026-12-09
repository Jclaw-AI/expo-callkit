// Resolves the library from the parent folder (../src) instead of npm.
const path = require("path");
const { getDefaultConfig } = require("expo/metro-config");

const projectRoot = __dirname;
const libraryRoot = path.resolve(projectRoot, "..");

const config = getDefaultConfig(projectRoot);
config.watchFolders = [libraryRoot];
config.resolver.nodeModulesPaths = [path.resolve(projectRoot, "node_modules")];
config.resolver.extraNodeModules = { "@jclaw-ai/expo-callkit": path.join(libraryRoot, "src") };
config.resolver.blockList = [new RegExp(`${path.join(libraryRoot, "node_modules").replace(/[/\\]/g, "[/\\\\]")}[/\\\\].*`)];

module.exports = config;
