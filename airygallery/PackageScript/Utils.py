# -*- coding: utf-8 -*-
import HTMLParser
import cgi
from email.mime.multipart import MIMEMultipart
from email.mime.text import MIMEText
import os
import ConfigParser
import smtplib
from xml.dom import  minidom
import time
import sys
reload(sys)
sys.setdefaultencoding('utf-8')

__author__ = 'Administrator'

class Utils:

    @staticmethod
    def removeFileInFirstDir(targetDir):
        if Utils.exists(targetDir):
            for file in os.listdir(targetDir):
                targetFile = os.path.join(targetDir,  file)
                if os.path.isfile(targetFile):
                    os.remove(targetFile)

    @staticmethod
    def exists(path):
        return os.path.exists(path)

    @staticmethod
    def existDirAndMake(path):
        if not Utils.exists(os.path.dirname(path)):
            os.makedirs(os.path.dirname(path))

    #读取配置文件信息
    @staticmethod
    def readConfig(fName, field, key):
        cnf = ConfigParser.ConfigParser()
        cnf.read(fName)
        return cnf.get(field, key)

    #调用linux系统命令
    @staticmethod
    def callCmd(cmd):
        return os.system(cmd)

    @staticmethod
    def callCmdEX(dir, cmd):
        if dir != None:
            os.chdir(dir)
        return os.system(cmd)

    #写文件
    @staticmethod
    def writeFile(path, content):
        Utils.existDirAndMake(path)
        f = open(path, "w")
        f.write(content)
        f.close()

    #读文件
    @staticmethod
    def readFile(path):
        if os.path.exists(path):
            f = open(path, "r")
            content = f.readlines()
            f.close()
        else:
            print (path, "不存在")
            content=[0]
        return content

    #将svn日志转换为html表格形式
    @staticmethod
    def gitLogToTable(fname):
        array = ""
        content = Utils.readFile(fname)
        for content in content:
            if content.startswith('Merge:'):
                continue
            if content == '\n' and array!='':
                content += '</br>'
                continue
            if content.startswith("commit"):
                if array != '':
                    content += '</td></tr>'
                array += "<tr bgcolor = '#c3e9ed'>"
            elif content.startswith("Author:"):
                array += "<td>"
                array += content
                array += "</td>"
            elif content.startswith('Date:'):
                array += "<td>"
                array += content
                array += "</td>"
                array += "</tr>"
                array += "<tr><td colspan='2'>"
            else:
                array += content + "</br>"


            #
            # if content.startswith("------") == -1:
            #     text = content.split("|")[:-1]
            #     if len(text) == 3:
            #         array += "<tr bgcolor = '#c3e9ed'>"
            #         for t in text:
            #             array += "<td>"
            #             array += t
            #             array += "</td>"
            #         array += "</tr>"
            #         array += "<tr><td colspan='3'>"
            #     else:
            #             array += content + "</br>"
            # else:
            #     array += "</td></tr>"
        return array #Utils.htmlToString(array)

    #修改打包所需修改的文件
    @staticmethod
    def chanageFile(isDebug):
        if isDebug:
            src = "DEBUG = false"
            dst = "DEBUG = true"
        else:
            dst = "DEBUG = false"
            src = "DEBUG = true"
        path = "app/src/main/java/com/jiubang/alock/test/debug/DebugSwitchList.java"
        content = Utils.readFile(path)
        array = "";
        for info in content:
            if info.find(src) != -1:
                array += info.replace(src, dst)
            else:
                array += info
        Utils.writeFile(path, array)

    @staticmethod
    def getTimeNow():
        return time.strftime("%Y-%m-%d %H:%M:%S", time.localtime())

    @staticmethod
    def renameFile(isDebug, path, tmpPath, svn, versionName, versionCode, channel):
        new_name = versionName + "_" + versionCode + "_svn" + svn + "_" + channel + "_staging_" + time.strftime("%Y_%m_%d", time.localtime()) + ".apk"
        if isDebug:
            old_name = "app-debug_signed_7zip_aligned.apk"
            new_name = "Whisper_debug_" + new_name
        else:
            old_name = "app-release_signed_7zip_aligned.apk"
            new_name = "Whisper_release_" + new_name

        rs = os.path.join(tmpPath, new_name)
        os.rename(os.path.join(path, old_name), rs)
        return os.path.abspath(rs)

    @staticmethod
    def parseXML(path, key):
        doc = minidom.parse(path)
        node = doc.getElementsByTagName("manifest")
        return node[0].getAttribute(key)

    @staticmethod
    def send_mail(service, user, pwd, _from, to, sub, content, fPath):

        #创建一个带附件的实例
        msg = MIMEMultipart()

        #发送内容
        att0 = MIMEText(content, 'html', 'utf-8')
        msg.attach(att0)

        #构造附件1
        # att1 = MIMEText(open(fPath, 'rb').read(), 'base64', 'utf-8')
        # att1["Content-Type"] = 'application/octet-stream'
        # att1["Content-Disposition"] = 'attachment; filename=' + os.path.basename(fPath)     #这里的filename可以任意写，写什么名字，邮件中显示什么名字
        # msg.attach(att1)
        #加邮件头

        msg['to'] = to
        to = list(str(to).split(','))
        msg['from'] = _from
        msg['subject'] = sub         #设置主题
        #发送邮件
        try:
            server = smtplib.SMTP()
            server.connect(service)
            server.login(user, pwd)    #XXX为用户名，XXXXX为密码
            print ('*******准备发送邮件****')
            server.sendmail(msg['from'], to, msg.as_string())
            server.quit()
            print ('发送成功')
        except Exception as e:
            print ('发送邮件错误'+e.message)

    @staticmethod
    def htmlToString(html):
        html_parser = HTMLParser.HTMLParser()
        return html_parser.unescape(html) #这样就得到了txt = '<abc>'

    @staticmethod
    def stringToHtml(txt):
        return cgi.escape(txt)

