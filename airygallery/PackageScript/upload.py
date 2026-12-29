# -*- coding: utf-8 -*-
# import time
# import urllib2
# import json
# import mimetypes
# import os
# import smtplib
import re

from biplist import *
from Utils import *
from email.mime.multipart import MIMEMultipart
from email.mime.text import MIMEText
import subprocess
# from gittle import Gittle ## 需要手动安装 pip install Gittle
import json
import sys

from autoBuild import PROJECT_NAME, PACKAGE_VERSION_CODE, PACKAGE_VERSION_NAME

reload(sys)
sys.setdefaultencoding('utf-8')

# 蒲公英应用上传地址
url = ' https://www.pgyer.com/apiv2/app/upload'
# 蒲公英提供的 用户Key
uKey = '646b71fd918e62876b65c632dd07e103'
# 蒲公英提供的 API Key
_api_key = 'e68706bdc46adfe78f1a42aaf62a6b2b'
# 二维码的网址
qrUrl = '';


def getVersionCode():
    try:
        bplistPath = '../' + PROJECT_NAME + '/Supporting Files/info.plist'
        plist = readPlist(bplistPath)
        versionCode = plist['CFBundleVersion']
        versionName = plist['CFBundleShortVersionString']
        if (versionName == '${MARKETING_VERSION}' or versionCode == '$(CURRENT_PROJECT_VERSION)'):
            versionCode, versionName = getVersionCodeFromXcode()

        # if (PACKAGE_VERSION_CODE != -1):
        #     versionCode = PACKAGE_VERSION_CODE
        # if (PACKAGE_VERSION_NAME != ''):
        #     versionName = PACKAGE_VERSION_NAME
        return versionCode, versionName
    except:
        print ("Not a plist:")
        versionCode, versionName = getVersionCodeFromXcode()
        return versionCode, versionName


def getVersionCodeFromXcode():
    projectFilePath = '../' + PROJECT_NAME + '.xcodeproj/project.pbxproj'
    versoin = 'unFind'
    version_name = 'unFind'
    with open(projectFilePath, 'r') as f:
        data = f.read()
        matchObj = re.search('MARKETING_VERSION.* =(.*);\n', data, flags=re.M | re.I)
        if matchObj:
            version_name = matchObj.group(1)  # group(1)是看里面有无括号

        matchObj = re.search("CURRENT_PROJECT_VERSION .*=(.*);\n", data, flags=re.M | re.I)
        if matchObj:
            versoin = matchObj.group(1)

    return versoin, version_name


# versionCode,versionName =  getVersionCode()

emailSender = 'atworkspace@aliyun.com'  # '' #'zhangjiemin@gomo.com'
emailUserName = 'atworkspace@aliyun.com'  # 'zhangjiemin005@163.com'  #zhangjiemin@gomo.com'
emailPassWord = 'ATtest2019'  # ''#'ppQZK&$OgQrqKHjx'
toEmail = 'chenyikang3gomo@dingtalk.com,chenrongsama@dingtalk.com,tanwenhaodd@dingtalk.com,funcin@dingtalk.com,uzq2399@dingtalk.com,huangyan96@dingtalk.com,eho2975@dingtalk.com,six3320@dingtalk.com,wanghao8730@dingtalk.com,xrd9337@dingtalk.com,nxa1501@dingtalk.com,zhouxiaoqing3883@dingtalk.com,linyunhui3gomo@dingtalk.com,yejie8870@dingtalk.com,ljw425951317@dingtalk.com,chenjiaying0617@dingtalk.com'  # 'glive@gomo.com'
emailSmtpServiece = 'smtp.aliyun.com'  # ''
emailContent = Utils.htmlToString("".join(Utils.readFile("emailTable")))

# 运行时环境变量字典
environsDict = os.environ
# 此次 jenkins 构建版本号
jenkins_build_number = 111  # environsDict['BUILD_ID']

jenkins_build_workspace = ''  # environsDict['JENKINS_HOME']

# /usr/bin/python /${WORKSPACE}/../pgy_jenkins.py

# git 本地地址 和 git 服务器地址配置
repo_path = '项目 本地地址'

repo_url = '项目远程git服务器地址'


# 获取 ipa 文件路径
def get_ipa_file_path():
    # 工作目录下面的 ipa 文件..
    rootDir = '/Users/zhangjiemin/home/IOSBuilder'
    for parent, dirnames, filenames in os.walk(rootDir):
        print(filenames)
        for fileName in filenames:
            print(fileName)
            if fileName.startswith('.') == False:
                extends = os.path.splitext(fileName)[1]
                if (extends == '.ipa'):
                    return rootDir + '/' + fileName


# ipa 文件路径
# ipa_file_path = get_ipa_file_path()
# ipa_file_path

# 处理 蒲公英 上传结果
def handle_resule(result):
    json_result = json.loads(result)
    if json_result['code'] is 0:
        print('*******文件上传成功****')
        print(json_result)
        return True, json_result['data']['buildFileSize'], str(json_result['data']['buildBuildVersion']), \
               json_result['data']['buildShortcutUrl'], json_result['data']['buildQRCodeURL']
    # send_Email(json_result)


# 发送邮件
def send_Email(json_result):
    print ('*******开始发送邮件****')
    appName = json_result['data']['appName']
    appKey = json_result['data']['appKey']
    appVersion = json_result['data']['appVersion']
    appBuildVersion = json_result['data']['appBuildVersion']
    appShortcutUrl = json_result['data']['appShortcutUrl']
    # 邮件接受者
    mail_receiver = ['xxxxx']

    # 根据不同邮箱配置 host，user，和pwd
    mail_host = 'smtp.qq.com'
    mail_port = 465
    mail_user = 'xxxxx@qq.com'
    mail_pwd = '密码key'
    mail_to = ','.join(mail_receiver)

    msg = MIMEMultipart()

    environsString = '<p><h3>本次打包相关信息</h3><p>'
    # environsString += '<p>ipa 包下载地址 : ' + 'wudizhi' + '<p>'
    environsString += '<p>蒲公英安装地址 : ' + 'http://www.pgyer.com/' + str(appShortcutUrl) + '<p><p><p><p>'
    # environsString += '<li><a href="itms-services://?action=download-manifest&url=https://ssl.pgyer.com/app/plist/' + str(appKey) + '"></a>点击直接安装</li>'
    environsString += '<p><h3>本次git提交相关信息</h3><p>'
    # 获取git最后一次提交信息
    lastCommitInfo = ''  # getCommitInfo()
    # #提交人
    # committer = lastCommitInfo['committer']['raw']
    # #提交信息
    # description = lastCommitInfo['description']

    environsString += '<p>' + '<font color="red">' + lastCommitInfo + '</font>' + '<p>'
    # environsString += '<p>Description：' + '<font color="red">' + description + '</font>' + '<p>'

    message = environsString
    body = MIMEText(message, _subtype='html', _charset='utf-8')
    msg.attach(body)
    msg['To'] = mail_to
    msg['from'] = 'xxxx@qq.com'
    msg['subject'] = 'iOS APP 最新打包文件'

    try:
        s = smtplib.SMTP()
        # 设置为调试模式，就是在会话过程中会有输出信息
        s.set_debuglevel(1)
        s.connect(mail_host)
        s.starttls()  # 创建 SSL 安全加密 链接

        s.login(mail_user, mail_pwd)

        s.sendmail(mail_user, mail_receiver, msg.as_string())
        s.close()

        print ('*******邮件发送成功****')
    except Exception:
        print('发送邮件出错')


#############################################################
# 蒲公英上传
# python 执行shell 命令
def run_cmd(cmd):
    try:
        import subprocess
    except ImportError:
        _, result_f, error_f = os.popen3(cmd)
    else:
        process = subprocess.Popen(cmd, shell=True,
                                   stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        result_f, error_f = process.stdout, process.stderr

    errors = error_f.read()
    if errors:  pass
    result_str = result_f.read().strip()
    if result_f:   result_f.close()
    if error_f:    error_f.close()

    return result_str


def run_cmd_async(cmd):
    try:
        import subprocess
    except ImportError:
        _, result_f, error_f = os.popen3(cmd)
    else:
        process = subprocess.Popen(cmd, shell=True)


def getSvnlog(new, old):
    fStr = '../git_log'
    if (old != 0):
        cmdStrrr = 'cd .. && git log  --since ' + str(old) + ' --until ' + str(new) + ' > ./git_log'
    else:
        cmdStrrr = 'cd .. && git log  --until ' + str(new) + '  > ./git_log'

    # cmdStrrr = 'svn log -r 40343:0 >./svn_log'
    # cmdStr='svn log - r '+new + ':' + old '> ./svn_log'
    t = Utils.callCmd(cmdStrrr)
    # dsa =  os.popen('svn log -r 40434:0')
    if t == 0:
        svnLog = Utils.gitLogToTable(fStr)
        if svnLog is None:
            svnLog = '<br/>'
        return svnLog
    else:
        print ("get Git log fail")
        return '<br/>'


# 获取本地的svn版本号
def getSvnCodeFromLocal():
    return Utils.readFile("../git")[0]


# 保存本地的svn版本号
def saveSvnCodeFromLocal(content):
    return Utils.writeFile("../git", content)


# 获取网络的svnCode
def getSvnCodeFromService():
    # result = None
    # fStr = './'+ "git_info"
    # Utils.existDirAndMake(fStr)
    # rs = os.system("cd .. && git info > " + fStr)
    # if rs == 0:
    #     fStr = '../' + "svn_info"
    #     f = open(fStr, "r")
    #
    #     # for content in f.readlines():
    #     #     if content.find("Last Changed Rev:") != -1:
    #     #         result = content.replace("Last Changed Rev:", "").strip()
    #     #         break;
    #     #     if content.find("最后修改的版本:") != -1:
    #     #         result = content.replace("最后修改的版本:", "").strip()
    #     #         break;
    #     f.close()
    # else:
    #     print ("get Svn log Code from service fail")
    #     exit(0)
    return time.time()


# 生成邮件内容
def genEmailContent(appSize, downloadUrl, qrUrl, buildVersion, configuration, environment, descr, sourceFrom):
    svn = getSvnCodeFromService()
    localSvn = getSvnCodeFromLocal()
    svnlog = getSvnlog(svn, localSvn)
    saveSvnCodeFromLocal(str(svn))
    environmentDescr = environment

    if environment == 'development':
        environmentDescr = "内测版本 --- 指定IOS设备可安装 "
    elif environment == 'enterprise':
        environmentDescr = "企业版本 --- 所有IOS设备可安装 "

    versionCode, versionName = getVersionCode()
    title = PROJECT_NAME + '_' + configuration.upper() + '_' + versionName + '_' + versionCode + '_' + 'svn_' + str(
        svn) + '_staging_' + time.strftime('%Y-%m-%d', time.localtime(time.time())) + '.ipa'

    content = emailContent.replace("{-1}", str(svn)).replace("{0}", 'AppStore').replace("{1}", versionCode).replace(
        "{12}", qrUrl).replace("{11}", sourceFrom) \
        .replace("{2}", versionName).replace("{3}", Utils.getTimeNow()).replace("{4}", appSize + "M") \
        .replace("{5}", svnlog).replace("{6}", downloadUrl).replace("{7}", descr).replace("{10}", '外网分发 (%s) ' % (
        environmentDescr))
    return content, title


def sendEmail(appSize, downloadUrl, qrUrl, buildVersion, configurasion, environment, descr, sourceFrom):
    content, title = genEmailContent(appSize, downloadUrl, qrUrl, buildVersion, configurasion, environment, descr,
                                     sourceFrom)

    # time.sleep(10)  #等待10s再发送邮件
    Utils.send_mail(emailSmtpServiece, emailUserName, emailPassWord, emailSender, toEmail, title, content, '')


#  -------------------------------执行文件上传和日志统计以及发送邮件功能--------------------------------------#
def uploadFileAndSymbols(ipaFilePath, dsymFilePath, configuration, environment, descr, sourceFrom):
    # sendEmail("213", url, "66", 'debug','development')
    global url
    global _api_key
    global uKey
    global qrUrl
    file_size = os.path.getsize(ipaFilePath)
    file_size_in_mb = '%.2f MB' % (file_size / 1024.0 / 1024.0)
    print ('*******发送邮件****')
    sendEmail(file_size_in_mb, '--', '--', '--', configuration, environment, descr, sourceFrom)

    # cmd = 'curl -F "file=@' + ipaFilePath + '" -F "uKey=' + uKey + '" -F "_api_key=' + _api_key + '" ' + url


#    cmd = 'curl -F "file=@' + ipaFilePath + '" -F "_api_key=' + _api_key + '" -F "buildInstallType=' + '2' + '" -F "buildPassword=1111"' + url
#    result = run_cmd(cmd)
#    if result:
#        print (result)
#        success, fileSize, appBuildVersion, url, qrUrl = handle_resule(result)
#        if success:  # 如果文件已经上传成功
#            fileSizeInMB = long(fileSize) / 1024.0 / 1024.0
#            fileSizeInMB = round(fileSizeInMB, 2)
#            url = 'https://www.pgyer.com/' + url
#            sendEmail(str(fileSizeInMB), url, qrUrl,str(appBuildVersion),configuration,environment,descr,sourceFrom)

#####--- 上传文件-----#####
#    print ('*******开始上传DSYM文件****')
#    goolgle_plist_path = '../../'+PROJECT_NAME+'/Supporting Files/GoogleService-Info.plist'
#    fabric_path  = './upload-symbols'
#    cmd = 'cd ../Pods/Fabric/ && '+ fabric_path + ' -gsp ' + goolgle_plist_path +  ' -p ios ' + dsymFilePath
# cmd = '/Applications/Fabric.app/Contents/MacOS/upload-symbols -gsp /Users/ateest/.jenkins/workspace/FACE_IOS/FaceMe/FaceMe/Supporting Files/GoogleService-Info.plist -p ios %s' %(dsymFilePath)
# cmd = '/Users/ateest/.jenkins/workspace/FACE_IOS/FaceMe/Pods/Fabric/upload-symbols -gsp /Users/ateest/.jenkins/workspace/FACE_IOS/FaceMe/FaceMe/Supporting Files/GoogleService-Info.plist  -p ios  '+dsymFilePath

#    process = subprocess.Popen(cmd, shell=True)
#    (stdoutdata, stderrdata) = process.communicate()


if __name__ == '__main__':
    uploadFileAndSymbols('', '', '', '')
