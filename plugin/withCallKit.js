// @ts-check
const fs = require("fs");
const path = require("path");
const {
  IOSConfig,
  withEntitlementsPlist,
  withInfoPlist,
  withXcodeProject,
} = require("expo/config-plugins");

/**
 * @typedef {object} CallKitPluginOptions
 * @property {boolean} [voipPush=true] Register PushKit at launch and add the `voip`, `audio`,
 *   `remote-notification` background modes. Set false if you only use local / foreground calls.
 * @property {"development" | "production"} [apsEnvironment] Adds the `aps-environment`
 *   entitlement (needed for VoIP and APNs pushes). Leave unset if you manage it elsewhere.
 * @property {boolean} [includesCallsInRecents=true] Show calls in the iPhone Recents list.
 * @property {string} [iconTemplate] Path (from the project root) to a monochrome PNG with
 *   transparency, shown as the app button on the CallKit screen (about 40×40 pt).
 * @property {string} [ringtone] Path (from the project root) to a sound file (.caf / .wav /
 *   .aiff, 30 s or shorter) used as the CallKit ringtone. Default: the system ringtone.
 * @property {string | false} [microphonePermission] NSMicrophoneUsageDescription. Only set
 *   when the app has none yet. `false` skips it.
 */

const ICON_FILE = "ExpoCallKitIcon.png";

/**
 * Copies a file into the iOS app target as a bundle resource.
 * @param {any} config
 * @param {string} source
 * @param {string} fileName
 */
function withResourceFile(config, source, fileName) {
  return withXcodeProject(config, (mod) => {
    const root = mod.modRequest.projectRoot;
    const projectName = mod.modRequest.projectName;
    if (!projectName) throw new Error("expo-callkit: iOS project name not found");
    const from = path.resolve(root, source);
    if (!fs.existsSync(from)) throw new Error(`expo-callkit: file not found: ${source}`);
    fs.copyFileSync(from, path.join(mod.modRequest.platformProjectRoot, projectName, fileName));
    if (!mod.modResults.hasFile(`${projectName}/${fileName}`)) {
      IOSConfig.XcodeUtils.addResourceFileToGroup({
        filepath: `${projectName}/${fileName}`,
        groupName: projectName,
        project: mod.modResults,
        isBuildFile: true,
      });
    }
    return mod;
  });
}

/**
 * @param {any} config
 * @param {CallKitPluginOptions} [options]
 */
function withCallKit(config, options = {}) {
  const {
    voipPush = true,
    apsEnvironment,
    includesCallsInRecents = true,
    iconTemplate,
    ringtone,
    microphonePermission = "通話で相手に声を届けるためにマイクを使います。 / The microphone is used to send your voice during calls.",
  } = options;

  config = withInfoPlist(config, (mod) => {
    const plist = mod.modResults;
    plist.ExpoCallKitVoIPPush = voipPush;
    plist.ExpoCallKitIncludesCallsInRecents = includesCallsInRecents;
    if (iconTemplate) plist.ExpoCallKitIconTemplate = ICON_FILE.replace(/\.png$/, "");
    if (ringtone) plist.ExpoCallKitRingtone = path.basename(ringtone);
    if (voipPush) {
      const modes = Array.isArray(plist.UIBackgroundModes) ? plist.UIBackgroundModes : [];
      plist.UIBackgroundModes = Array.from(new Set([...modes, "voip", "audio", "remote-notification"]));
    }
    if (microphonePermission && !plist.NSMicrophoneUsageDescription) {
      plist.NSMicrophoneUsageDescription = microphonePermission;
    }
    return mod;
  });

  if (apsEnvironment) {
    config = withEntitlementsPlist(config, (mod) => {
      mod.modResults["aps-environment"] = apsEnvironment;
      return mod;
    });
  }

  if (iconTemplate) config = withResourceFile(config, iconTemplate, ICON_FILE);
  if (ringtone) config = withResourceFile(config, ringtone, path.basename(ringtone));

  return config;
}

module.exports = withCallKit;
