use framework "Foundation"
use scripting additions

on run arguments
    set commandName to item 1 of arguments
    try
        if application id "com.apple.dt.Xcode" is not running then
            if commandName is "list" then return ""
            error "Xcode was closed. Open the project and refresh the list."
        end if
        if commandName is "list" then return my openWorkspaces()
        if commandName is not in {"build", "run"} then error "Unknown Xcode action."
        set progressPath to ""
        if commandName is "build" and (count of arguments) ≥ 3 then
            set candidatePath to item 3 of arguments
            if candidatePath starts with "/" then
                if (current application's NSFileManager's defaultManager()'s fileExistsAtPath:candidatePath) as boolean then set progressPath to candidatePath
            end if
        end if
        return my performWorkspaceAction(commandName, item 2 of arguments, progressPath)
    on error detail number errorNumber
        if errorNumber is -1743 then
            error "Allow bananaShell to control Xcode in System Settings > Privacy & Security > Automation." number errorNumber
        end if
        error detail number errorNumber
    end try
end run

on openWorkspaces()
    set workspaceFields to {}
    tell application id "com.apple.dt.Xcode"
        repeat with workspaceRef in (every workspace document)
            try
                set workspacePath to path of workspaceRef
                if workspacePath is not missing value and workspacePath is not "" then
                    set workspaceName to name of workspaceRef
                    set schemeName to ""
                    try
                        set schemeName to name of (active scheme of workspaceRef)
                    end try
                    if workspaceName is missing value then set workspaceName to workspacePath
                    if schemeName is missing value then set schemeName to ""
                    set destinationName to my runDestinationName(workspaceRef, workspacePath, schemeName)
                    set end of workspaceFields to workspacePath
                    set end of workspaceFields to workspaceName
                    set end of workspaceFields to schemeName
                    set end of workspaceFields to destinationName
                end if
            on error detail number errorNumber
                if errorNumber is not -1728 then error detail number errorNumber
            end try
        end repeat
    end tell
    if workspaceFields is {} then return ""
    -- NUL separates fields without splitting paths or scheme names that contain whitespace.
    set delimiter to character id 0
    set AppleScript's text item delimiters to delimiter
    return (workspaceFields as text) & delimiter
end openWorkspaces

on runDestinationName(workspaceRef, workspacePath, schemeName)
    tell application id "com.apple.dt.Xcode"
        try
            -- Resolve the destination first so the name is read on Xcode's returned object.
            set destinationRef to get active run destination of workspaceRef
            set destinationName to get name of destinationRef
            if destinationName is not missing value and destinationName is not "" then return destinationName
        end try
        try
            set destinationName to get name of active run destination of workspaceRef
            if destinationName is not missing value and destinationName is not "" then return destinationName
        end try
        try
            set destinationName to get name of device of active run destination of workspaceRef
            if destinationName is not missing value and destinationName is not "" then return destinationName
        end try
    end tell

    -- A saved destination is a snapshot. Run continues to use Xcode's live selection.
    try
        set {devicePlatform, deviceLocation, deviceModel, concreteDevice} to my savedRunDestination(workspacePath, schemeName)
    on error
        return ""
    end try
    if devicePlatform is "macosx" and deviceLocation is "dvtdevice-local-computer:localhost" then return "My Mac · saved"

    try
        set deviceIdentifier to ((current application's NSString's stringWithString:deviceLocation)'s componentsSeparatedByString:":")'s lastObject() as text
        set coreDevicePrefix to "DVTCoreDevice-"
        if deviceIdentifier starts with coreDevicePrefix then set deviceIdentifier to text ((length of coreDevicePrefix) + 1) thru -1 of deviceIdentifier
        set matchingNames to {}
        tell application id "com.apple.dt.Xcode"
            repeat with destinationRef in (get run destinations of workspaceRef)
                try
                    if (platform of destinationRef) is devicePlatform then
                        set candidateID to device identifier of device of destinationRef
                        if candidateID is deviceIdentifier or candidateID is deviceLocation then
                            set destinationName to get name of destinationRef
                            if destinationName is not missing value and destinationName is not "" and destinationName is not in matchingNames then
                                set end of matchingNames to destinationName
                            end if
                        end if
                    end if
                end try
            end repeat
        end tell
        if (count of matchingNames) is 1 then return item 1 of matchingNames & " · saved"
    end try
    if devicePlatform is "iphoneos" and concreteDevice then
        if deviceModel starts with "iPhone" then return "iPhone · saved"
        if deviceModel starts with "iPad" then return "iPad · saved"
    end if
    return ""
end runDestinationName

on savedRunDestination(workspacePath, schemeName)
    if workspacePath ends with ".xcodeproj" then set workspacePath to workspacePath & "/project.xcworkspace"
    set userDirectory to (current application's NSUserName() as text) & ".xcuserdatad"
    set statePath to workspacePath & "/xcuserdata/" & userDirectory & "/UserInterfaceState.xcuserstate"
    set stateData to current application's NSData's dataWithContentsOfFile:statePath
    if stateData is missing value then error "Saved Xcode state is unavailable."

    -- Round-trip as XML and expose archive references as ordinary dictionary values.
    -- Reading the plist never instantiates any archived classes.
    set serializer to current application's NSPropertyListSerialization
    set archive to serializer's propertyListWithData:stateData options:0 format:(missing value) |error|:(missing value)
    set xmlData to serializer's dataWithPropertyList:archive format:(current application's NSPropertyListXMLFormat_v1_0) options:0 |error|:(missing value)
    set xmlText to current application's NSString's alloc()'s initWithData:xmlData encoding:(current application's NSUTF8StringEncoding)
    set xmlText to xmlText's stringByReplacingOccurrencesOfString:"<key>CF$UID</key>" withString:"<key>bananaArchivedUID</key>"
    set plistData to xmlText's dataUsingEncoding:(current application's NSUTF8StringEncoding)
    set plist to serializer's propertyListWithData:plistData options:0 format:(missing value) |error|:(missing value)
    set objects to plist's objectForKey:"$objects"
    set topLevel to plist's objectForKey:"$top"
    set workspaceState to my archiveObject(topLevel's objectForKey:"State", objects)
    set documentState to my archiveField(workspaceState, "IDEWorkspaceDocument", objects)
    if schemeName is not "" then
        set savedScheme to my archiveField(documentState, "ActiveScheme", objects)
        set savedSchemeName to my archiveField(savedScheme, "IDENameString", objects)
        considering case
            if (savedSchemeName as text) is not schemeName then error "Saved Xcode destination belongs to another scheme."
        end considering
    end if
    set destinationState to my archiveField(documentState, "ActiveRunDestination", objects)
    set devicePlatform to my archiveField(destinationState, "targetDevicePlatform", objects)
    set deviceLocation to my archiveField(destinationState, "targetDeviceLocation", objects)
    set deviceModel to ""
    set concreteDevice to false
    try
        set deviceModel to (my archiveField(destinationState, "targetDeviceModelCode", objects)) as text
        set concreteDevice to (my archiveField(destinationState, "targetDeviceIsConcrete", objects)) as boolean
    end try
    return {devicePlatform as text, deviceLocation as text, deviceModel, concreteDevice}
end savedRunDestination

on archiveField(fields, fieldName, objects)
    set keys to fields's objectForKey:"NS.keys"
    set valuesList to fields's objectForKey:"NS.objects"
    set keyCount to keys's |count|() as integer
    if keyCount is not (valuesList's |count|() as integer) then error "Invalid saved Xcode state."
    repeat with keyIndex from 0 to (keyCount - 1)
        set keyNode to my archiveObject(keys's objectAtIndex:keyIndex, objects)
        if (keyNode as text) is fieldName then
            return my archiveObject(valuesList's objectAtIndex:keyIndex, objects)
        end if
    end repeat
    error "Missing saved Xcode field " & fieldName
end archiveField

on archiveObject(referenceNode, objects)
    set referenceIndex to referenceNode's objectForKey:"bananaArchivedUID"
    if referenceIndex is missing value then error "Invalid saved Xcode reference."
    set objectIndex to referenceIndex as integer
    if objectIndex < 0 or objectIndex ≥ (objects's |count|() as integer) then error "Invalid saved Xcode state."
    return objects's objectAtIndex:objectIndex
end archiveObject

on performWorkspaceAction(commandName, workspacePath, progressPath)
    tell application id "com.apple.dt.Xcode"
        set matchingWorkspaces to every workspace document whose path is workspacePath
        if matchingWorkspaces is {} then error "This project is no longer open in Xcode. Refresh the list."
        set workspaceRef to item 1 of matchingWorkspaces
        if loaded of workspaceRef is false then error "Xcode is still loading this project. Try again when it finishes."

        if commandName is "run" then
            set actionResult to run workspaceRef
        else
            set actionResult to build workspaceRef
            set previousProgress to ""
            repeat until completed of actionResult is true
                if progressPath is not "" then
                    try
                        set progressState to my buildProgressState(status of actionResult)
                        if progressState is not "" and progressState is not previousProgress then
                            my publishBuildProgress(progressState, progressPath)
                            set previousProgress to progressState
                        end if
                    end try
                end if
                delay 0.5
            end repeat
        end if
        if commandName is "run" and (completed of actionResult is false) then
            -- Xcode owns this run session. The terminal can immediately choose another project.
            set delimiter to character id 0
            return "requested" & delimiter & delimiter
        end if
        set actionStatus to status of actionResult
        set logText to ""
        try
            set logText to build log of actionResult
        end try
        if logText is missing value then set logText to ""

        if actionStatus is succeeded then
            set outcome to "succeeded"
        else if actionStatus is cancelled then
            set outcome to "cancelled"
        else
            set outcome to "failed"
            if actionStatus is error occurred then
                try
                    set details to error message of actionResult
                    if details is not missing value then set logText to logText & linefeed & details
                end try
            end if
        end if
    end tell
    set delimiter to character id 0
    return outcome & delimiter & logText & delimiter
end performWorkspaceAction

on buildProgressState(actionStatus)
    -- Xcode's scheme-action-status enum uses srsn for not yet started and srsr for running.
    if actionStatus is «constant srs srsn» then return "queued"
    if actionStatus is «constant srs srsr» then return "running"
    return ""
end buildProgressState

on publishBuildProgress(progressState, progressPath)
    set progressText to current application's NSString's stringWithString:progressState
    progressText's writeToFile:progressPath atomically:true encoding:(current application's NSUTF8StringEncoding) |error|:(missing value)
end publishBuildProgress
