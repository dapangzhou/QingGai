"""轻改聊天入口的请求、直接覆盖、重试时效及失效反馈检查。

在 comber 目录中用 Python 3 启动。读取工作树的请求准备及重试逻辑。
在临时文件夹编译纯测试程序。使用模拟编辑器和虚构资料，核对首轮及复核正文，回放虚构结果并在写入处截停。
不会读取真实窗口、剪贴板、聊天、服务密钥或进行网络请求。
本测试不验证真实宿主焦点、菜单或 HTTP 传输。源码结构有变时请重新核对截取位置。
"""
from pathlib import Path
import subprocess
import sys
import tempfile

def section(source, start, end):
    text = Path("Sources", source + ".swift").read_text(encoding="utf-8")
    if text.count(start) != 1:
        raise ValueError(f"{source} 的起始标记已变化，请核对测试位置")
    i = text.index(start)
    j = text.index(end, i + len(start))
    return text[i:j]

# 测试替身仅提供本次流程用到的界面状态。没有系统授权调用和真实写入方法。
code='''import AppKit
import CryptoKit
final class Composer {
    static var fake=Composer()
    static func active()->Composer?{fake}
    let pid:pid_t = -1
    var embedded=false, known=true, writable=true, observed=true, focused=true
    var incomplete=false, readCount=0, beforeRequest="", afterRequest=""
    var value:String?="前段演示。请整理学习计划。后段演示。"
    var log="历史云杉", session="测试"; var selection:String?=nil
    var selectedRange:NSRange?=NSRange(location:0,length:0)
    func current(_ s:String)->Bool{focused && value?.utf16.elementsEqual(s.utf16)==true && Composer.fake===self}
    func identical(to other:Composer)->Bool{other===self}
}
struct ThreadStamp {
    let identified:Bool,canWrite:Bool, session:String
    let status="测试",target="通用"
    var document:String?{identified ? session : nil}
    init(_ c:Composer){session=c.session;identified=c.known;canWrite=c.writable}
    func matches(_ c:Composer)->Bool{session==c.session && identified==c.known}
}
struct ChatAccess {static func allowed()->Bool { true }}
struct Timing {static var now:Double{ 0.5 }}
struct DummyUI {
    struct Badge { func dismiss(){} }
    let badge=Badge(),waiting=false
    func hide(){}
}
struct TaskStore{let list=ServiceList()}
@MainActor struct ProjectData {
    let library=LibraryStore()
}
enum Stage {case generate,context,review,check;var canStop:Bool{true}}
struct Transcript {
    static func collect(_ c:Composer,draft:String,options:HistoryOptions,skip:Bool,speed:Speed,style:Style) async throws->History {
        c.readCount+=1
        if c.beforeRequest=="改字"{ c.value="其他草稿" }
        if c.beforeRequest=="移动选区"{ c.selectedRange=NSRange(location:1,length:0) }
        if c.beforeRequest=="失焦再返回"{ WriteGuard.last?.valid=false }
        if skip || !options.enabled { return .empty("无上文") }
        return .init(turns:[.init(user:c.log,assistant:"历史橡树"),.init(user:"历史丹桂",assistant:"答复玉兰")],label:c.incomplete ? "部分上文":"测试")
    }
}
final class WriteGuard {
    static weak var last:WriteGuard?
    var valid=true,observingFocus=true
    func watch(_ c:Composer){observingFocus=c.observed; WriteGuard.last=self}
}
'''
code += section("Composer", "struct SelectionGuard:", "enum AX {")
code += section("Studio", "enum Disclosure {", "    static func remember")
code += "    static func remember(_ p: Delivery) {}\n}\n"
code+='''
@MainActor final class TestApp {
    let services=TaskStore(), ui=DummyUI(), studio=ProjectData()
    var standalone=false,writing=false,serviceActive=false,paused=false,comparing=false
    var running:Task<Void,Never>?, stage=Stage.generate, owner:Composer?,lastValue:String?
    var lastSession:(stamp:ThreadStamp,id:UUID)?
    var started=0.0,finished=0.0,delta="",lastEvent="ready"
    var chosenOptions=RunOptions.current,chosenStyle=Style.smart,chosenSpeed=Speed.smart,requestedMode:PrivacyLevel?
    var lastDestination="",detached=false,activeSelection:NSRange?,noteUntil=Date.distantPast
    var activeWriteGuard:WriteGuard?,liveTargetGuard:WriteGuard?,retryField:Composer?,retryValue:String?,retryPlan:RunOptions?
    var retryStamp:ThreadStamp?,ownerStamp:ThreadStamp?,activeStamp:ThreadStamp?
    var previous:Revision?
    var modalActive=false, duringModal="", returnedAt:Date?
    var pending:(selection:SelectionGuard?,revision:Revision,why:[String])?
    var localOnly=false,retried=false,ticket:UUID?,origin:(Composer,String)?,lastTurns=0,contextState="",contextStatus=""
    var fail=false, deny=false, written=[String](), held=[String]()
    var output="请整理详细学习计划。", detailed=[Bool](), warnings=["模拟待核对"], decision="模拟"
    var captured:[String]=[],questions:[String]=[],notice=""
    func message(_ text:String,_ seconds:Double=3.0){notice=text;noteUntil=Date().addingTimeInterval(seconds)}
    func tick(){
        if !modalActive && activeWriteGuard?.valid==false && ticket != nil { cancel("focus-changed") }
    }
    func askPermission(){ fatalError() }
    func retryConnection(){ fatalError() }
    func compare(){ fatalError() }
    func clearEdits(){ previous=nil;pending=nil;owner=nil;ownerStamp=nil;lastValue=nil }
    func cancel(_ reason:String){ticket=nil;running=nil;lastEvent=reason}
    func previewHistory(_ h:History,reason:String?){}
    func awaitFocus(_ c:Composer,_ raw:String,_ stamp:ThreadStamp) async throws{
        precondition(modalActive)
        tick()
        if duringModal=="重挂失败"{c.observed=false}
        if duringModal=="换聊"{c.session="另一聊"}
        if duringModal=="改字"{c.value="其他内容"}
        if duringModal=="移动选区"{c.selectedRange=NSRange(location:1,length:0)}
        if duringModal=="新增保护词"{
            let d=UserDefaults.standard
            var values=d.volatileDomain(forName:UserDefaults.argumentDomain)
            values["blockedTerms3"]="🐋请整理"
            d.setVolatileDomain(values,forName:UserDefaults.argumentDomain)
        }
        c.focused=true
        tick()
    }
    func askLocal(_ title:String,_ details:String,items:[String],preview:String?=nil)->Int{
        precondition(modalActive)
        questions.append(title); detailed.append(preview != nil)
        activeWriteGuard?.valid=false; Composer.fake.focused=false; tick()
        return deny ? 0:1
    }
    func openStudio(_ page:Int,seed:String){}
    func retain(_ raw:String,_ result:String,_ reason:String){held.append(result)}
    func startWrite(_ c:Composer,raw:String,result:String,selection:SelectionGuard?,undo:Bool,watch:WriteGuard,sourceDate:Date?){
        precondition(!undo && selection?.valid(c,raw)==true && watch.valid)
        precondition(!modalActive)
        written.append(result); owner=c;ownerStamp=ThreadStamp(c);lastValue=result;pending=nil
        c.value=result;c.selection=nil;c.selectedRange=NSRange(location:result.utf16.count,length:0)
        previous=Revision(before:raw,after:result,at:Date(),style:chosenStyle,speed:chosenSpeed,options:chosenOptions)
    }
'''
# 保留入口、选区、偏好及请求确认流程。生成预览后以固定值模拟成功或失败。
begin = section("App", "    func retryFailure() {", "                    let cacheKey = try LocalCache.digest")
begin = begin.replace("NSRunningApplication(processIdentifier: c.pid)?.activate()", '// 测试无宿主，不执行激活操作')
code += begin
code+='''
                    self.captured.append(try packet.preview())
                    if packet.cap > 1 {
                        let request=try packet.request(UUID(),key:"",second:"请整理详细学习计划。")
                        self.captured.append(String(decoding: request.httpBody!,as:UTF8.self))
                    }
                    if self.fail {throw Problem("模拟请求失败")}
                    switch c.afterRequest {
                    case "失焦再返回": fence.valid=false
                    case "换聊": c.session="别的会话"
                    case "变更": c.value="另写了新草稿。"
                    case "换框": Composer.fake=Composer()
                    case "移动选区": c.selectedRange=NSRange(location:1,length:0)
                    case "附加对象": c.embedded=true
                    case "开启先对比": UserDefaults.standard.setVolatileDomain(["review":true,"alwaysHistory":true,"historyScope":3],forName:UserDefaults.argumentDomain)
                    case "改成仅预览": UserDefaults.standard.setVolatileDomain(["v4.write":3,"alwaysHistory":true,"historyScope":3],forName:UserDefaults.argumentDomain)
                    default: break
                    }
                    let edit=EditOutcome(text:self.output,warnings:self.warnings,decision:self.decision)
'''
after = section("App", "                    // The original can expire during generation", "    func recordWrite(")
# Simulate time passing inside the model call without modifying the computer clock.
code += after.replace("Date().timeIntervalSince(prior.at)", "(self.returnedAt ?? Date()).timeIntervalSince(prior.at)")
code+='''}
@main @MainActor enum Run {
static func main() async throws {
    let d = UserDefaults.standard
    let saved=d.volatileDomain(forName:UserDefaults.argumentDomain)
    defer { d.setVolatileDomain(saved,forName:UserDefaults.argumentDomain) }
    var problems=0
    let retries=["选区改写后重试","选区失败","选区预览重试","选区取消","选区移位","面板仅草稿","普通重试","全局关闭上文","上文变动",
        "手动勾选","单次隔离","Shift","偏好变化取消","偏好变化确认","重试加保护词","未确认重试","选区重试收紧"]
    let rejected=["读不到范围","选区不完整","未锁定","未监听","嵌入对象","仅本机拒绝远程","发送前改字","发送前移动选区","发送前失焦再返回","首用换聊","首用改字","首用移动选区","首用重挂失败"]
        + ["选区跨项目词首","选区跨项目词尾","选区内项目词","选区跨全局词","选区旁文凭据","选区旁文全局词","选区旁文对象","选区首用新增保护词"]
    let held=["返回前变更","返回前换框","返回前换聊","返回前移动选区","返回前失焦再返回","返回前附加对象",
        "选区返回前变更","选区返回前移动选区","选区返回前失焦再返回"]
    let manual=["先对比","仅预览","返回前改成仅预览","返回前开启先对比","选区预览重试"]
    let kinds=retries+rejected+held+manual.filter{!retries.contains($0)}+["选区保留分隔","未确认","截图原句","带警告","无警告","空结果","相同结果",
        "用户预览上文","无上文澄清","隐私增强","首用拒绝","首用允许","主动预览请求","附带项目","上文不完整","选区全空白","连续优化",
        "选区项目词在旁文","选区合并超限","选区决策原稿","整稿决策原稿","选区拼接保护词"]
    precondition(Set(kinds).count==kinds.count)
    for kind in kinds {
        let c=Composer();Composer.fake=c
        let app=TestApp()
        var conf:[String:Any]=["v4.privacy":0,"v4.preview":false,"v4.write":0,"review":false,Profile.general.key:"偏好浅蓝",
            "v4.routing":0,"v4.single":false,"disableProfile3":false,"noHistory":false,"alwaysHistory":true,"historyScope":3,
            "v4.mask":false,"v4.route.review":"","blockedTerms3":""]

        if kind=="仅预览"{conf["v4.write"]=3}
        if kind=="先对比" || kind=="选区预览重试"{conf["review"]=true}
        if kind=="主动预览请求"{conf["v4.preview"]=true}
        d.setVolatileDomain(conf,forName:UserDefaults.argumentDomain)
        let sample=try Delivery("测试",speed:.smart,style:.smart,service:.legacy,mode:.standard)
        conf[Disclosure.signature(sample)] = !kind.contains("首用")
        if kind=="隐私增强"{conf["v4.privacy"]=2}
        if kind=="选区跨全局词"{conf["blockedTerms3"]="🐋请整理"}
        if kind=="选区旁文全局词"{conf["blockedTerms3"]="尾段玫瑰"}
        if kind=="仅本机拒绝远程"{app.requestedMode = .local}
        d.setVolatileDomain(conf,forName:UserDefaults.argumentDomain)
        let fragment=kind=="选区保留分隔" ? "\\r\\n  请整理学习计划。 \\n" : kind=="选区全空白" ? "   ":"请整理学习计划。"
        let partial=kind.hasPrefix("选区")
        let isolated=partial || kind.hasPrefix("未确认") || kind=="单次隔离" || kind=="Shift" || kind=="上文不完整"
        let hasBook=isolated || kind=="面板仅草稿" || kind=="附带项目"
        let prefix="外段海星。🐋", suffix="间隔。"+fragment+"尾段玫瑰。"
        if partial {
            c.value=prefix+fragment+suffix
            if kind=="选区旁文凭据"{c.value!+="密码：演示虚构内容"}
            if kind=="选区旁文对象"{c.value!+="\\u{fffc}"}
            c.selection=fragment;c.selectedRange=(c.value! as NSString).range(of:fragment)
        }
        if hasBook {
            var book=Notebook(title:"虚构项目",note:"项目翠竹")
            switch kind {
            case "选区跨项目词首": book.terms="🐋请整理"
            case "选区跨项目词尾": book.terms="计划。间隔"
            case "选区内项目词": book.terms="整理学习"
            case "选区项目词在旁文": book.terms="尾段玫瑰"
            case "选区拼接保护词": book.terms="🐋请整理详细"
            default: break
            }
            let lib=app.studio.library
            lib.loadFixture(LocalLibrary(books:[book],preferences:["资料偏好百合"]))
            lib.selected=book.id;lib.bind("测试")
        }
        if kind.hasPrefix("未确认") || kind=="首用重挂失败" || kind=="未锁定" || kind=="未监听"{c.known=false}
        if kind=="未锁定"{c.writable=false}
        if kind=="未监听"{c.observed=false}
        if kind=="嵌入对象"{c.embedded=true}
        if kind=="读不到范围"{c.selectedRange=nil}
        if kind=="选区不完整"{c.selection=nil}
        if kind=="上文不完整"{c.value="继续"; c.incomplete=true}
        if kind=="截图原句"{
            c.value="每次对话都弹出截图，完全没必要。"
            app.output="不要每次对话都弹出截图。"
            app.warnings=["新增或与已知条件冲突　不要"]
        }
        if kind=="空结果"{app.output="  \\n"}
        if kind=="选区合并超限"{app.output=String(repeating:"甲",count:15999)}
        if kind.hasSuffix("决策原稿"){app.decision="原稿"}
        if kind=="相同结果"{app.output=c.value!}
        if kind=="无警告"{app.warnings=[]}
        if kind=="首用拒绝"{app.deny=true}
        if kind.hasPrefix("首用"){app.duringModal=String(kind.dropFirst(2))}
        if kind=="选区首用新增保护词"{app.duringModal="新增保护词"}
        if kind=="无上文澄清"{c.value="帮我买一台电脑。"}
        if kind.hasPrefix("发送前"){c.beforeRequest=String(kind.dropFirst(3))}
        if kind.hasPrefix("返回前"){c.afterRequest=String(kind.dropFirst(3))}
        if kind.hasPrefix("选区返回前"){c.afterRequest=String(kind.dropFirst(5))}
        app.fail=["选区失败","选区取消","选区移位","选区重试收紧","Shift","单次隔离","未确认重试"].contains(kind)
        let failed=app.fail
        if kind=="单次隔离"{app.requestedMode = .isolated}
        var opt=RunOptions.current
        opt.speed = .smart; opt.choose(.fixed,rounds:.three)
        if kind=="面板仅草稿" || kind=="无上文澄清"{opt.choose(.none)}
        if kind=="手动勾选" {
            let h=try await Transcript.collect(c,draft:c.value!,options:opt.history,skip:false,speed:.smart,style:.smart)
            var mask=TurnMask(h);mask.selected=[1];opt.mask=mask
        }
        let original=c.value!
        app.trigger(options:opt,previewOnly:kind=="用户预览上文",draftOnly:kind=="Shift" || kind=="单次隔离")
        app.requestedMode=nil
        await app.running?.value
        if retries.contains(kind) {
            if kind=="选区取消"{c.selectedRange=NSRange(location:0,length:0);c.selection=nil}
            if kind=="选区移位"{c.selectedRange=(original as NSString).range(of:fragment,options:.backwards)}
            if kind=="选区重试收紧"{conf["v4.privacy"]=1}
            if kind=="重试加保护词"{conf["blockedTerms3"]="学习计划"}
            if kind=="上文变动"{c.log="新上文黑松"}
            if kind=="全局关闭上文"{conf["noHistory"]=true}
            if kind.hasPrefix("偏好变化"){conf[Profile.general.key]="偏好粉红";app.deny=kind=="偏好变化取消"}
            d.setVolatileDomain(conf,forName:UserDefaults.argumentDomain)
            if !app.fail && !partial{app.output="请整理另一版学习计划。"}
            if app.fail {app.fail=false;app.retryFailure()} else {app.trigger(retry:true)}
            await app.running?.value
        }
        if kind=="连续优化"{
            precondition(c.value==app.output)
            app.output="请进一步整理每周学习计划。"
            app.trigger(options:opt);await app.running?.value
        }
        let noSend=rejected.contains(kind) || ["首用拒绝","用户预览上文","选区全空白"].contains(kind)
        let stop=["重试加保护词","选区改写后重试","选区取消","选区移位","上文变动","偏好变化取消"].contains(kind)
        let generations=noSend ? 0 : (retries.contains(kind) && !stop || kind=="连续优化" ? 2:1)
        let review=manual.contains(kind)
        let noWrite=noSend || review || held.contains(kind) || kind=="空结果" || kind=="相同结果"
            || kind=="选区合并超限" || kind=="选区拼接保护词" || kind.hasSuffix("决策原稿")
        let writes=noWrite ? 0:generations - (failed ? 1:0)
        let detailed=["附带项目","主动预览请求","面板仅草稿","隐私增强"].contains(kind) || kind.hasPrefix("偏好变化")
        let questions=kind=="面板仅草稿" ? 2 : (detailed || kind.contains("首用") ? 1:0)
        var ok = !app.modalActive && app.captured.count==2*generations && app.written.count==writes
            && app.held.count==(held.contains(kind) ? 1:0) && (app.pending != nil)==review
            && app.questions.count==questions && app.detailed.allSatisfy{$0==detailed}
        if isolated && kind != "上文不完整" && c.readCount != 0 {ok=false}
        if kind=="上文不完整" && c.readCount != 2 {ok=false}
        if kind=="用户预览上文" && app.lastEvent != "local-preview"{ok=false}
        if kind=="连续优化" && app.previous?.before != "请整理详细学习计划。"{ok=false}
        if let result=app.written.last {
            let selected=kind=="选区保留分隔" ? "\\r\\n  "+app.output+" \\n":app.output
            let expected=partial ? prefix+selected+suffix:app.output
            if !stop && !expected.utf16.elementsEqual(result.utf16) {ok=false}
        }
        for (i,body) in app.captured.enumerated(){
            let allowContext = !isolated && kind != "面板仅草稿" && kind != "无上文澄清" && !(kind=="全局关闭上文" && i>=2)
            let flags=[body.contains("外段海星"),body.contains("尾段玫瑰"),body.contains("项目翠竹"),body.contains("资料偏好百合"),body.contains("历史云杉"),body.contains("历史丹桂"),body.contains("偏好浅蓝") || body.contains("偏好粉红")]
            let desired=[false,false,hasBook && !isolated,hasBook && !isolated,allowContext && kind != "手动勾选",allowContext,!isolated && kind != "隐私增强"]
            if flags != desired || body.contains("新上文黑松"){print("标记不符",kind,i,flags,desired);ok=false}
        }
        if !ok {problems += 1; print("记录",app.lastEvent,app.notice,app.questions,app.held.count,c.readCount)}
        print(ok ? "PASS":"FAIL",kind,app.captured.count,app.questions.count,app.written.count)
    }
    print(kinds.count,"组入口与请求正文，失败",problems)
    // A click may arrive before the next timer tick. No real editor, service, clipboard or clock change.
    let recovery=["失败后换框","失败后换聊","失败后改字","失败后超时","失败后时钟回拨","原稿过期","原稿时钟回拨","原稿有效","回包时超时","回包时时钟回拨","待核对过期","待核对时钟回拨","原稿编码变化"]
    let earlier=problems
    for kind in recovery {
        let c=Composer(); Composer.fake=c
        let app=TestApp()
        var config:[String:Any]=["v4.privacy":0,"v4.preview":false,
            "v4.mask":false,"v4.routing":0,"v4.single":false,"v4.route.review":"",
            "noHistory":true,"disableProfile3":true,"blockedTerms3":""]
        d.setVolatileDomain(config,forName:UserDefaults.argumentDomain)
        let sample=try Delivery("测试",speed:.smart,style:.smart,service:.legacy)
        config[Disclosure.signature(sample)]=true
        d.setVolatileDomain(config,forName:UserDefaults.argumentDomain)
        var opt=RunOptions.current
        opt.speed = .smart; opt.choose(.none)
        if kind.hasPrefix("失败后") {
            app.fail=true; app.trigger(options:opt)
            await app.running?.value
            guard app.captured.count==2, app.retryPlan != nil else {throw Problem("未建立模拟重试")}
            app.captured=[]; app.notice=""; app.fail=false
            switch kind {
            case "失败后换框": Composer.fake=Composer()
            case "失败后换聊": c.session="新会话"
            case "失败后改字": c.value="更新后的草稿"
            case "失败后超时": app.noteUntil = .distantPast
            default: app.noteUntil=Date().addingTimeInterval(60)
            }
            app.retryFailure()
        } else {
            let age:TimeInterval=kind.hasPrefix("回包时") ? 599 : (kind.hasSuffix("回拨") ? -5 : (kind=="原稿有效" ? 599:600))
            if kind.hasPrefix("回包时"){app.returnedAt=Date().addingTimeInterval(kind.hasSuffix("回拨") ? -605:2)}
            if kind=="原稿编码变化"{
                c.value="请整理Cafe\\u{301}的报价"
                app.lastValue="请整理Café的报价"
                app.owner=c; app.ownerStamp=ThreadStamp(c)
            }
            let prior=Revision(before:"请整理我的采买清单。",after:app.lastValue ?? c.value!,
                at:Date().addingTimeInterval(kind=="原稿编码变化" ? 0 : -age),style:.smart,speed:.smart,options:opt)
            if kind.hasPrefix("待核对") {
                app.pending=(nil,prior,["模拟提示"])
                app.previous=Revision(before:"另一份草稿",after:c.value!,at:Date(),style:.smart,speed:.smart)
            } else {app.previous=prior}
            app.trigger(retry:true)
        }
        await app.running?.value
        let pass=kind.hasPrefix("回包时")
            ? app.captured.count==2 && app.written.isEmpty && app.held.isEmpty && app.pending==nil && app.lastEvent=="expired"
            : kind=="原稿有效"
            ? app.captured.count==2 && app.captured.allSatisfy{$0.contains("采买清单")}
            : app.captured.isEmpty && !app.notice.isEmpty && app.retryPlan==nil
        if !pass {problems+=1}
        print(pass ? "PASS":"FAIL",kind,app.captured.count)
    }
    print(recovery.count,"组重试时效及失效反馈，失败",problems-earlier)
    if problems > 0 {exit(1)}
}
}
'''

modules = ("Engine", "Context", "Policy", "Audit", "Services", "ModelAPI", "V4Core", "Library")
files = [str(Path("Sources", name + ".swift")) for name in modules]
if "NSRunningApplication(" in code or "Engine.edit(" in code:
    raise RuntimeError("截取范围与离线测试要求不符，停止编译")
with tempfile.TemporaryDirectory(prefix="qinggai-retry-check-") as root:
    fixture = Path(root, "RetryScope.swift")
    app = Path(root, "RetryScope")
    fixture.write_text(code, encoding="utf-8")
    result = subprocess.run(["swiftc", "-swift-version", "5", "-target", "arm64-apple-macosx14.0",
                             "-D", "QINGGAI_TEST", "-warnings-as-errors", "-parse-as-library", "-whole-module-optimization",
                             "-Onone", *files, str(fixture), "-o", str(app)])
    if result.returncode:
        sys.exit(2)
    run = subprocess.run([str(app)], timeout=30)
    sys.exit(run.returncode if run.returncode in (0, 1) else 2)
