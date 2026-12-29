# -*- coding: utf-8 -*-
import argparse
import os
import sys
import subprocess
import upload
import zipfile
from biplist import *
from Utils import *
reload(sys)
sys.setdefaultencoding('utf-8')


PROJECT_NAME = 'AiryGallery'
# 与 Xcode PRODUCT_NAME 一致，导出为 LiteGallery.ipa
DEFAULT_PRODUCT_NAME = 'AiryGallery'
DEFAULT_WORKSPACE = '../AiryGallery.xcworkspace'
DEFAULT_SCHEME = 'AiryGallery_dev'
SDK = "iphoneos"


#configuration for iOS build setting
ENVIRONMENT = "development"
CONFIGURATION = "Debug"
EXPORT_OPTIONS_PLIST = "./dev_exportOptions.plist"
#会在桌面创建输出ipa文件的目录
EXPORT_MAIN_DIRECTORY = "~/Desktop/"
#导出IPA的文件目录
EXPORT_IPA_DIR = "./exportIPA"
#打包的描述
PACKAGE_DESCRBE = "常规打包，请测试功能"

#打包的源文件来源
PACKAGE_CODE_SOURCE = "主包"

# 打包的版本号
PACKAGE_VERSION_CODE = -1

#打包的版本名
PACKAGE_VERSION_NAME = -1


def project_root():
    """仓库根目录（PackageScript 的上一级）"""
    return os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'))


def pods_required_files():
    """拉取代码后编译所必需的 Pods 文件（无 pod 环境时依赖仓库内完整 Pods）"""
    root = project_root()
    return [
        os.path.join(root, 'Pods/Target Support Files/Pods-AiryGallery_dev/Pods-AiryGallery_dev.release.xcconfig'),
        os.path.join(root, 'Pods/Target Support Files/Pods-AiryGallery_dev/Pods-AiryGallery_dev-frameworks-Release-input-files.xcfilelist'),
        os.path.join(root, 'Pods/Target Support Files/Alamofire/Alamofire.release.xcconfig'),
        os.path.join(root, 'Pods/Manifest.lock'),
    ]


def verify_pods_present():
    """校验仓库内 Pods 是否齐全；缺文件则直接失败并提示"""
    missing = [p for p in pods_required_files() if not os.path.exists(p)]
    if missing:
        print "Pods incomplete (this machine may not run pod install). Missing:"
        for p in missing:
            print "  - %s" % (p)
        print "Please commit a full Pods/ from a machine that can run: pod install"
        sys.exit(1)
    print ">>>> Pods ok (skip pod install)"


def run_pod_install_if_needed(force=False):
    """
    可选：本机有 pod 时可刷新依赖。
    打包机若不能装 CocoaPods，应跳过（默认），直接使用仓库中的完整 Pods。
    """
    root = project_root()
    if not force:
        verify_pods_present()
        return
    print ">>>> pod install @ %s" % (root)
    cmd = 'cd "%s" && pod install' % (root)
    process = subprocess.Popen(cmd, shell=True)
    process.wait()
    if process.returncode != 0:
        print "pod install failed, abort archive"
        sys.exit(process.returncode)
    verify_pods_present()
    print ">>>> pod install ok"


def cleanArchiveFile(archiveFile):
    cleanCmd = "rm -r %s" % (archiveFile)
    process = subprocess.Popen(cleanCmd, shell=True)
    process.wait()
    print "cleaned archiveFile: %s" % (archiveFile)



# 创建输出ipa文件路径: ~/Desktop/{scheme}{2016-12-28_08-08-10}
def buildExportDirectory(scheme):
    dateCmd = 'date "+%Y-%m-%d_%H-%M-%S"'
    process = subprocess.Popen(dateCmd, stdout=subprocess.PIPE, shell=True)
    (stdoutdata, stderrdata) = process.communicate()
    exportDirectory = "%s%s%s" % (EXPORT_MAIN_DIRECTORY, scheme, stdoutdata.strip())
    return exportDirectory


def buildArchivePath(tempName):
    process = subprocess.Popen("pwd", stdout=subprocess.PIPE)
    (stdoutdata, stderrdata) = process.communicate()
    archiveName = "%s.xcarchive" % (tempName)
    archivePath = stdoutdata.strip() + '/' + archiveName
    return archivePath


def getIpaPath(exportPath):
    cmd = "ls %s" % (exportPath)
    process = subprocess.Popen(cmd, stdout=subprocess.PIPE, shell=True)
    (stdoutdata, stderrdata) = process.communicate()
    ipaName = stdoutdata.strip()
    ipaPath = exportPath + "/" + ipaName
    return ipaPath


def exportArchive(scheme, archivePath):
    exportDirectory = buildExportDirectory(scheme)
    exportCmd = "xcodebuild -exportArchive -archivePath %s -exportPath %s -exportOptionsPlist %s" % (
    archivePath, exportDirectory, EXPORT_OPTIONS_PLIST)
    process = subprocess.Popen(exportCmd, shell=True)
    (stdoutdata, stderrdata) = process.communicate()
    print exportCmd
    signReturnCode = process.returncode
    if signReturnCode != 0:
        print "export %s failed" % (scheme)
        return ""
    else:
        return exportDirectory


def buildProject(project, scheme):
    archivePath = buildArchivePath(scheme)
    print "archivePath: " + archivePath
    archiveCmd = 'xcodebuild -project %s -scheme %s -configuration %s archive -archivePath %s -destination generic/platform=iOS' % (
    project, scheme, CONFIGURATION, archivePath)
    process = subprocess.Popen(archiveCmd, shell=True)
    process.wait()
    print archiveCmd

    archiveReturnCode = process.returncode
    if archiveReturnCode != 0:
        print "archive workspace %s failed" % (workspace)
        cleanArchiveFile(archivePath)
    else:
        exportDirectory = exportArchive(scheme, archivePath)
        cleanArchiveFile(archivePath)
        if exportDirectory != "":
            ipaPath = getIpaPath(exportDirectory)



def buildWorkspace(workspace, scheme):
    global CONFIGURATION
    global ENVIRONMENT
    global PACKAGE_DESCRBE
    global PACKAGE_CODE_SOURCE
    global PRODUCT_NAME

    archivePath = buildArchivePath(scheme)
    print "archivePath: " + archivePath
    # archiveCmd = 'xcodebuild -workspace %s -scheme %s -configuration %s archive -archivePath %s -destination generic/platform=iOS build CODE_SIGN_IDENTITY="%s" APP_PROFILE="%s" ' % (
    # workspace, scheme, CONFIGURATION,archivePath,CODE_SIGN_IDENTITY,PROVISIONING_PROFILE)
#    subprocess.Popen('rvm use system', shell=True)   #如果更改过RVM，则需要将打包环境从默认的换为系统ruby
    archiveCmd = 'xcodebuild -workspace %s -scheme %s -configuration %s archive -archivePath %s -destination generic/platform=iOS' % (
        workspace, scheme, CONFIGURATION, archivePath)
    process = subprocess.Popen(archiveCmd, shell=True)
    process.wait()
    archiveReturnCode = process.returncode
    if archiveReturnCode != 0:
        print "archive workspace %s failed" % (workspace)
        cleanArchiveFile(archivePath)
    else:
        exportSignAchive = exportArchiveAndSign(scheme, archivePath)
        if exportSignAchive is not None :
            ipaFilePath = EXPORT_IPA_DIR + "/%s.ipa" % (PRODUCT_NAME)
            dsymFilePath = archivePath + "/dSYMs/"
            dsymFilePath = zip_ya(dsymFilePath, archivePath)
            upload.uploadFileAndSymbols(ipaFilePath, dsymFilePath, CONFIGURATION, ENVIRONMENT, PACKAGE_DESCRBE,PACKAGE_CODE_SOURCE)
    #cleanArchiveFile(archivePath)

def dfs_get_zip_file(input_path,result):
    files = os.listdir(input_path)
    for file in files:
        result.append(input_path+file)

def zip_path(input_path,output_path,output_name):

    f = zipfile.ZipFile(output_path+'/'+output_name,'w',zipfile.ZIP_STORED)
    filelists = []
    dfs_get_zip_file(input_path,filelists)

    for file in filelists:
        f.write(file,os.path.basename(file))
    f.close()
    return output_path+'/'+output_name


def zip_ya(startdir,output_dir):
    file_news = output_dir + '/dYSMs.zip'  # 压缩后文件夹的名字
    z = zipfile.ZipFile(file_news, 'w', zipfile.ZIP_STORED)  # 参数一：文件夹名
    for dirpath, dirnames, filenames in os.walk(startdir):
        fpath = dirpath.replace(startdir, '')  # 这一句很重要，不replace的话，就从根目录开始复制
        fpath = fpath and fpath + os.sep or ''  # 这句话理解我也点郁闷，实现当前文件夹以及包含的所有文件的压缩
        for filename in filenames:
            z.write(os.path.join(dirpath, filename), fpath + filename)
            print ('压缩成功')
    z.close()
    return file_news


def exportArchiveAndSign(scheme, archivePath):
    exportDirectory = buildExportDirectory(scheme)
    exportPath = EXPORT_IPA_DIR
    exportOptionsPlist = EXPORT_OPTIONS_PLIST
    exportCmd = 'xcodebuild -exportArchive -archivePath %s -exportPath %s -exportOptionsPlist %s build CODE_SIGN_IDENTITY="%s" APP_PROFILE="%s" ' % (
        archivePath, exportPath, exportOptionsPlist, CODE_SIGN_IDENTITY, PROVISIONING_PROFILE)
    process = subprocess.Popen(exportCmd, shell=True)
    (stdoutdata, stderrdata) = process.communicate()
    signReturnCode = process.returncode
    if signReturnCode != 0:
        print "export %s failed" % (scheme)
        return None
    else:
        return exportDirectory

def xcbuild(options):
    global  CODE_SIGN_IDENTITY
    global  PROVISIONING_PROFILE
    global  EXPORT_OPTIONS_PLIST
    global  ENVIRONMENT
    global  PACKAGE_DESCRBE
    global  CONFIGURATION
    global  PACKAGE_CODE_SOURCE
    global PACKAGE_VERSION_CODE
    global PACKAGE_VERSION_NAME
    global PRODUCT_NAME

    workspace = options.workspace
    scheme = options.scheme
    CONFIGURATION = options.configure
    ENVIRONMENT = options.environment
    describe = options.describe
    packageCode = options.trunk
    PRODUCT_NAME = options.productName or DEFAULT_PRODUCT_NAME

    if options.versionCode is not None and options.versionCode != str(-1):
        PACKAGE_VERSION_CODE = options.versionCode
    if options.versionName is not None and options.versionName != str(-1):
        PACKAGE_VERSION_NAME = options.versionName
    modify_infoPlist()
    if describe is not None:   #如果有定义描述，则使用新定义的描述
        PACKAGE_DESCRBE = describe
        print describe

    if packageCode is not None:   #如果打包的来源不为空
        if(packageCode == 'release'):
            PACKAGE_CODE_SOURCE = 'Release 分支包'
        elif(packageCode == 'trunk'):
            PACKAGE_CODE_SOURCE = "trunk 主包"
        else:
            PACKAGE_CODE_SOURCE = packageCode


    print ENVIRONMENT == 'development'
    # 与工程 Team JM72M7Y2SH / Automatic 对齐
    if ENVIRONMENT == 'development':
        CODE_SIGN_IDENTITY = "Apple Development"
        PROVISIONING_PROFILE = ""
        EXPORT_OPTIONS_PLIST = "./dev_exportOptions.plist"
    elif ENVIRONMENT == 'ad_hoc':
        CODE_SIGN_IDENTITY = "iPhone Distribution"
        PROVISIONING_PROFILE = "ADHOC_FACETEST"
        EXPORT_OPTIONS_PLIST = "./adhoc_exportOptions.plist"
    else:
        print "error, cannot recognize evironment param"
        return

    # 打包机通常不能 pod install：默认只校验仓库内完整 Pods
    run_pod_install_if_needed(force=getattr(options, 'pod_install', False))

    if workspace is not None:
        buildWorkspace(workspace, scheme)


def main():
 
    parser = argparse.ArgumentParser(description="AiryGallery IPA 打包脚本")
    parser.add_argument("-p", "--productName",
                        help="产物名，导出为 {productName}.ipa",
                        default=DEFAULT_PRODUCT_NAME,
                        metavar=DEFAULT_PRODUCT_NAME)
    parser.add_argument("-w", "--workspace",
                        help="Build the workspace name.xcworkspace.",
                        default=DEFAULT_WORKSPACE,
                        metavar="litegallery.xcworkspace")
    parser.add_argument("-s", "--scheme",
                        help="litegallery_dev（日常）或 litegallery_dis（正式）",
                        default=DEFAULT_SCHEME,
                        metavar="litegallery_dev")
    parser.add_argument("-c", "--configure",
                        help="Debug / Release",
                        default="Debug",
                        metavar="Debug")
    parser.add_argument("-e", "--environment",
                        help="development 或 ad_hoc",
                        default="development",
                        metavar="development")
    parser.add_argument("-t", "--trunk",
                        help="源码来源标记：release / trunk / 自定义文案")
    parser.add_argument("-d", "--describe",
                        help="describe what is the package for",
                        metavar="describe")
    parser.add_argument("-vc", "--versionCode",
                        help="version code",
                        metavar="-1")
    parser.add_argument("-vn", "--versionName",
                        help="version name",
                        metavar="")
    parser.add_argument("--pod-install",
                        dest="pod_install",
                        action="store_true",
                        help="本机可执行 CocoaPods 时，打包前先 pod install；打包机勿加此参数")
    options = parser.parse_args()
    print "options: %s" % (options)

    xcbuild(options)


def modify_infoPlist():
    # development → Dev；ad_hoc → Dis
    if ENVIRONMENT == 'ad_hoc':
        relative = 'Other/Dis/Info.plist'
    else:
        relative = 'Other/Dev/Info.plist'
    bplistPath = os.path.join(project_root(), PROJECT_NAME, relative)
    if not os.path.exists(bplistPath):
        print "Info.plist not found: %s" % (bplistPath)
        return
    plist = readPlist(bplistPath)
    if PACKAGE_VERSION_CODE != -1 and PACKAGE_VERSION_CODE:
        plist['CFBundleVersion'] = str(PACKAGE_VERSION_CODE)
    if PACKAGE_VERSION_NAME != -1 and PACKAGE_VERSION_NAME:
        plist['CFBundleShortVersionString'] = PACKAGE_VERSION_NAME
    writePlist(plist, bplistPath, False)
    print "updated Info.plist: %s" % (bplistPath)


if __name__ == '__main__':
    main()
