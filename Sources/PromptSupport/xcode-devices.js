ObjC.import('Foundation');

// xb reads one status row, then device rows, each with four NUL-delimited fields.
function run() {
    const files = $.NSFileManager.defaultManager;
    const directory = ObjC.unwrap($.NSTemporaryDirectory()) + 'banana-xcode-devices-' + ObjC.unwrap($.NSUUID.UUID.UUIDString);
    const privatePermissions = $.NSDictionary.dictionaryWithObjectForKey(0o700, $.NSFilePosixPermissions);
    if (!files.createDirectoryAtPathWithIntermediateDirectoriesAttributesError(directory, false, privatePermissions, null)) {
        return encodeInventory(null, null);
    }

    const simulatorPath = directory + '/simulators.json';
    const devicePath = directory + '/devices.json';
    let simulator;
    let device;
    try {
        // Give simctl an outer deadline too, even if the simulator service does not respond.
        const deadline = $.NSProcessInfo.processInfo.systemUptime + 6;
        simulator = startQuery(['simctl', 'list', 'devices', 'booted', '--json'], simulatorPath);
        device = startQuery(['devicectl', 'list', 'devices', '--quiet', '--timeout', '5', '--json-output', devicePath]);
        const queries = [simulator, device].filter(Boolean);
        while (queries.some(task => task.isRunning) && $.NSProcessInfo.processInfo.systemUptime < deadline) {
            $.NSThread.sleepForTimeInterval(0.05);
        }
        return encodeInventory(
            readQuery(simulator, simulatorPath, simulatorRows),
            readQuery(device, devicePath, physicalDeviceRows)
        );
    } finally {
        for (const task of [simulator, device]) {
            if (task && task.isRunning) task.terminate;
        }
        files.removeItemAtPathError(directory, null);
    }
}

function startQuery(args, outputPath) {
    const files = $.NSFileManager.defaultManager;
    const task = $.NSTask.alloc.init;
    const nullDevice = $.NSFileHandle.fileHandleWithNullDevice;
    let output;
    try {
        if (outputPath) {
            if (!files.createFileAtPathContentsAttributes(outputPath, $.NSData.data, $.NSDictionary.dictionary)) return null;
            output = $.NSFileHandle.fileHandleForWritingAtPath(outputPath);
            if (output.isNil()) return null;
        }
        task.launchPath = '/usr/bin/xcrun';
        task.arguments = args;
        task.standardInput = nullDevice;
        task.standardOutput = output || nullDevice;
        task.standardError = nullDevice;
        task.launch;
        return task;
    } catch (_) {
        return null;
    } finally {
        if (output && !output.isNil()) output.closeFile;
    }
}

// Distinguish successful empty inventory from a command or schema failure.
function readQuery(task, path, parse) {
    if (!task || task.isRunning || task.terminationStatus !== 0) return null;
    try {
        const json = $.NSString.stringWithContentsOfFileEncodingError(path, $.NSUTF8StringEncoding, null);
        return parse(JSON.parse(ObjC.unwrap(json)));
    } catch (_) {
        return null;
    }
}

function simulatorRows(data) {
    if (!data || !data.devices || typeof data.devices !== 'object' || Array.isArray(data.devices)) return null;
    const rows = [];
    for (const runtime of Object.keys(data.devices)) {
        const devices = data.devices[runtime];
        if (!Array.isArray(devices)) return null;
        const os = runtime.replace(/^com\.apple\.CoreSimulator\.SimRuntime\./, '')
            .replace(/^([^-]+)-(\d+(?:-\d+)*)$/, (_, name, version) => `${name} ${version.replace(/-/g, '.')}`);
        for (const device of devices) {
            if (device && device.state === 'Booted' && typeof device.name === 'string') {
                rows.push(['simulator', device.name, os, 'Booted']);
            }
        }
    }
    return rows;
}

function physicalDeviceRows(data) {
    if (!data || !data.result || !Array.isArray(data.result.devices)) return null;
    if (data.info && data.info.outcome && data.info.outcome !== 'success') return null;
    const rows = [];
    for (const device of data.result.devices) {
        if (!device || typeof device !== 'object') continue;
        const properties = device.properties || {};
        const state = properties.state || {};
        const connection = properties.connection || {};
        const hardware = properties.hardware || {};
        const software = properties.software || {};
        const legacyDevice = device.deviceProperties || {};
        const legacyConnection = device.connectionProperties || {};
        const legacyHardware = device.hardwareProperties || {};
        const reality = field(hardware.reality || legacyHardware.reality).toLowerCase();
        const transport = field(connection.transportType || legacyConnection.transportType).toLowerCase();
        if (reality === 'simulated' || device.visibilityClass === 'simulators' || transport === 'samemachine') continue;

        const name = state.name || legacyDevice.name || hardware.marketingName || legacyHardware.marketingName || 'Apple device';
        const version = software.osVersionNumber && software.osVersionNumber.stringValue || software.osVersionNumber;
        const os = [hardware.platform || legacyHardware.platform, field(version) || legacyDevice.osVersionNumber].map(field).filter(Boolean).join(' ');
        const connectionState = field(connection.state || legacyConnection.tunnelState).toLowerCase();
        const status = {
            connected: 'Connected', available: 'Available', unavailable: 'Unavailable',
            // A closed tunnel can also describe a reachable device that is idle.
            disconnected: 'Tunnel closed', connecting: 'Connecting'
        }[connectionState] || 'Status unknown';
        const transportLabel = { wired: 'Wired', localnetwork: 'Network' }[transport];
        rows.push(['device', name, os, status === 'Connected' && transportLabel ? `${status} · ${transportLabel}` : status]);
    }
    return rows;
}

function field(value) {
    return typeof value === 'string' ? value.replace(/[\x00-\x1f\x7f-\x9f]+/g, ' ').trim() : '';
}

function encodeInventory(simulators, devices) {
    const rows = [['status', simulators ? 'ok' : 'unavailable', devices ? 'ok' : 'unavailable', '']];
    for (const group of [simulators, devices]) {
        if (!group) continue;
        for (const row of group) rows.push(row);
    }
    return rows.map(row => row.map(field).join('\0')).join('\0') + '\0';
}
