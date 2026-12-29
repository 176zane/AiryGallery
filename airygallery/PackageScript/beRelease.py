import sys
import os
from biplist import *
import subprocess

PROJECT_NAME = ''
PROJECT_PACKAGE_NAME = ''
DEBUG_SIGNATURE_NAME = ''
RELEASE_SIGNATURE_NAME = ''
DEBUG_SIGNATURE_ID = ''
RELEASE_SIGNATURE_ID = ''
DEBUG_PP_SPECIFIER = ''
RELEASE_PP_SPECIFIER = ''
TEAM_ID = ''
WORK_SPACE_PATH = ''
FABRIC_SHELL = ''


def readConfig():
    global PROJECT_NAME
    global PROJECT_PACKAGE_NAME

    global DEBUG_SIGNATURE_ID

    global RELEASE_SIGNATURE_ID
    global DEBUG_PP_SPECIFIER
    global RELEASE_PP_SPECIFIER
    global TEAM_ID
    global WORK_SPACE_PATH
    global  FABRIC_SHELL
    srcPath = './projectS.plist'
    settingPlist = readPlist(srcPath)
    PROJECT_NAME = settingPlist['projectName']
    PROJECT_PACKAGE_NAME = settingPlist['BM']
    DEBUG_SIGNATURE_ID = settingPlist['debug_signature_id']

    RELEASE_SIGNATURE_ID = settingPlist['release_signature_id']

    DEBUG_PP_SPECIFIER = settingPlist['debug_pp_specifier']
    RELEASE_PP_SPECIFIER = settingPlist['release_pp_specifier']

    TEAM_ID = settingPlist['teamID']
    WORK_SPACE_PATH = settingPlist['workspacePath']

    FABRIC_SHELL = settingPlist['FabricShell']

def revertCode():
    archiveCmd = 'cd .. &&svn revert -R ./' + '  --username zhangjiemin --password BITzjm622588'
    process = subprocess.Popen(archiveCmd, shell=True)
    process.wait()
    archiveCmd = 'cd .. && svn update --username zhangjiemin --password BITzjm622588'
    process = subprocess.Popen(archiveCmd, shell=True)
    process.wait()


# replace Config Plist
def replaceConfigPlist():
    # change firebase config file
    srcPath = '../' + PROJECT_NAME + '/Supporting Files/configure/GoogleService-Info.release.plist'
    desPath = '../' + PROJECT_NAME + '/Supporting Files/configure/GoogleService-Info.plist'
    debugPath =  '../' + PROJECT_NAME + '/Supporting Files/configure/GoogleService-Info.debug.plist'
    os.rename(desPath,debugPath)
    os.rename(srcPath, desPath)
    os.rename(debugPath,srcPath)

    # change sdkURL config file
    srcPath = '../' + PROJECT_NAME + '/Supporting Files/configure/urlConfigurationData.release.plist'
    desPath = '../' + PROJECT_NAME + '/Supporting Files/configure/urlConfigurationData.plist'
    debugPath =  '../' + PROJECT_NAME + '/Supporting Files/configure/urlConfigurationData.debug.plist'
    os.rename(desPath,debugPath)
    os.rename(srcPath, desPath)
    os.rename(debugPath,srcPath)

    # replace AppConfig File
    srcPath = '../' + PROJECT_NAME + '/Supporting Files/configure/config.release.plist'
    desPath = '../' + PROJECT_NAME + '/Supporting Files/configure/config.plist'
    debugPath =  '../' + PROJECT_NAME + '/Supporting Files/configure/config.debug.plist'
    os.rename(desPath,debugPath)
    os.rename(srcPath, desPath)
    os.rename(debugPath,srcPath)


# change packageID
def changePackageID():
    srcPath = '../' + PROJECT_NAME + '.xcodeproj/project.pbxproj'
    dstPath = '../' + PROJECT_NAME + '.xcodeproj/project.pbxproj.bak'
    fileContent = ''
    flag = 'debug'
    try:
        filePointer = open(srcPath, 'r', 4096)
        writerPointer = open(dstPath, 'w', 4096)
    except IOError, e:
        print "*** file open error:", e
    else:
        for line in filePointer:
            if '/* Debug */' in line:
                flag = 'debug'
            if '/* Release */' in line:
                flag = 'release'
            if 'ORGANIZATIONNAME' in line:
                line = '\t\t\t\tORGANIZATIONNAME =' + PROJECT_PACKAGE_NAME + ';\n'
            elif 'PRODUCT_BUNDLE_IDENTIFIER' in line:
                if flag == 'debug':
                    line = '\t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = ' + PROJECT_PACKAGE_NAME + ';\n'
                else:
                    line = '\t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = ' + PROJECT_PACKAGE_NAME + ';\n'
            elif 'PROVISIONING_PROFILE_SPECIFIER' in line:
                if flag == 'debug':
                    line = '\t\t\t\tPROVISIONING_PROFILE_SPECIFIER = '+DEBUG_PP_SPECIFIER+';\n'
                else:
                    line = '\t\t\t\tPROVISIONING_PROFILE_SPECIFIER = '+RELEASE_PP_SPECIFIER+';\n'
            elif 'PROVISIONING_PROFILE' in line:
                if flag == 'debug':
                    line = '\t\t\t\tPROVISIONING_PROFILE = '+DEBUG_SIGNATURE_ID+';\n'
                else:
                    line = '\t\t\t\tPROVISIONING_PROFILE = '+RELEASE_SIGNATURE_ID+';\n'
            elif 'DEVELOPMENT_TEAM' in line:
                    line = '\t\t\t\tDEVELOPMENT_TEAM = '+TEAM_ID+';\n'
            elif '/* ShellScript */' in line:
                    flag = 'yes'
            elif flag == 'yes' and 'shellScript' in line :
                    flag = 'no'
                    line =  '\t\t\t\tshellScript = "\\"${PODS_ROOT}/Fabric/run\\" '+FABRIC_SHELL+'\\n";\n'
            writerPointer.write(line)
        os.remove(srcPath)
        os.rename(dstPath, srcPath)

def changeSchemeAndFabricScript():
    srcPath = '../' + PROJECT_NAME + '.xcodeproj/xcshareddata/xcschemes/'+PROJECT_NAME+'.xcscheme'
    dstPath = '../' + PROJECT_NAME + '.xcodeproj/xcshareddata/xcschemes/'+PROJECT_NAME+'.xcscheme.bak'
    try:
        filePointer = open(srcPath, 'r', 4096)
        writerPointer = open(dstPath, 'w', 4096)
    except IOError, e:
        print "*** file open error:", e
    else:
        flag = 'no'
        for line in filePointer:
            if '<LaunchAction' in line :
                flag = 'step1'
                # continue
            elif flag == 'step1' and 'buildConfiguration' in line :
                flag = 'step2'
                line = '\t\t\t\tbuildConfiguration="Release"\n'
            elif flag == 'step2' and 'selectedDebuggerIdentifier' in line:
                flag = 'step3'
                line = '\t\t\t\tselectedDebuggerIdentifier = ""\n'
            elif flag == 'step3' and 'selectedLauncherIdentifier' in line:
                flag = 'no'
                line = '\t\t\t\tselectedLauncherIdentifier = "Xcode.IDEFoundation.Launcher.PosixSpawn"\n'
            writerPointer.write(line)
        os.remove(srcPath)
        os.rename(dstPath, srcPath)

# change Fabric Setting if it Exist
def changeFabricSettingIfExist():
    srcPath = '../' + PROJECT_NAME + '/Supporting Files/Info.plist'
    fabricSet = './projectS.plist'
    infoPlist = readPlist(srcPath)
    fabricSetPlist = readPlist(fabricSet)
    if fabricSetPlist is not None:
        infoPlist["Fabric"] = fabricSetPlist['Fabric']
    writePlist(infoPlist, srcPath, True)

def autoOpen():
    archiveCmd = 'open '+WORK_SPACE_PATH
    process = subprocess.Popen(archiveCmd, shell=True)


def main():
    # convert origin code
    readConfig()
    revertCode()
    changeFabricSettingIfExist()
    changePackageID()
    replaceConfigPlist()
    changeSchemeAndFabricScript()
    autoOpen()


if __name__ == '__main__':
    main()
