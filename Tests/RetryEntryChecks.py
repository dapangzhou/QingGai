"""轻改聊天入口的 24 组请求检查和 10 组重试时效及失效反馈检查。

在 comber 目录中用 Python 3 启动。读取工作树的请求准备及重试逻辑。
在临时文件夹编译纯测试程序。使用模拟编辑器和虚构资料，截停在生成请求正文处，分别检查首轮和复核正文。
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
    let embedded=false, pid:pid_t = -1
    var value:String?="前段演示。请整理学习计划。后段演示。"
    var log="历史云杉", session="测试"; var selection:String?=nil
    var selectedRange:NSRange?=NSRange(location:0,length:0)
    func current(_ s:String)->Bool{value?.utf16.elementsEqual(s.utf16)==true && Composer.fake===self}
    func identical(to other:Composer)->Bool{other===self}
}
struct ThreadStamp {
    let identified=true,canWrite=true, status="测试",target="通用"
    let document:String?
    init(_ c:Composer){document=c.session}
    func matches(_ c:Composer)->Bool{document==c.session}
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
        if skip || !options.enabled { return .empty("无上文") }
        return .init(turns:[.init(user:c.log,assistant:"历史橡树"),.init(user:"历史丹桂",assistant:"答复玉兰")],label:"测试")
    }
}
final class WriteGuard {
    let valid=true,observingFocus=true
    func watch(_ c:Composer){}
}
'''
code += section("Bridge", "struct SelectionGuard:", "struct HeldResult")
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
    var pending:(selection:SelectionGuard?,revision:Revision,why:[String])?
    var localOnly=false,retried=false,ticket:UUID?,origin:(Composer,String)?,lastTurns=0,contextState="",contextStatus=""
    var fail=false, choice=1, deny=false; var asked=0, answer=""
    var captured:[String]=[],questions:[String]=[],notice=""
    func message(_ text:String,_ seconds:Double=3.0){notice=text;noteUntil=Date().addingTimeInterval(seconds)}
    func tick(){}
    func askPermission(){ fatalError() }
    func retryConnection(){ fatalError() }
    func compare(){ fatalError() }
    func clearEdits(){ fatalError() }
    func cancel(_ reason:String){lastEvent=reason}
    func previewHistory(_ h:History,reason:String?){}
    func awaitFocus(_ c:Composer,_ raw:String,_ stamp:ThreadStamp) async throws{}
    func clarify(_ draft:String,_ q:[Question])throws->String{asked+=q.count;return draft+answer}
    func askLocal(_ title:String,_ details:String,items:[String],preview:String?=nil)->Int{questions.append(title); if title=="选择改写范围"{return choice};return deny ? 0:1}
    func openStudio(_ page:Int,seed:String){}
    func retain(_ raw:String,_ result:String,_ reason:String){fatalError()}
    func startWrite(_ c:Composer,raw:String,result:String,selection:SelectionGuard?,undo:Bool,watch:WriteGuard){fatalError()}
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
                    let edit=EditOutcome(text:"请整理详细学习计划。",warnings:["模拟待核对"],decision:"模拟")
'''
code += section("App", "                    var result = edit.text", "    func undo() {")
code+='''}
@main @MainActor enum Run {
static func main() async throws {
    let d = UserDefaults.standard
    let saved=d.volatileDomain(forName:UserDefaults.argumentDomain)
    defer { d.setVolatileDomain(saved,forName:UserDefaults.argumentDomain) }
    var problems=0
    let kinds=["选区不动","选区失败","选区取消","选区移位","参考全文","参考全文再隔离","全文","面板仅草稿","普通","全局关闭上文","上文变动","手动勾选","单次隔离","Shift","偏好变化取消","偏好变化确认","澄清选购","澄清PPT解释","澄清报价","预算重试","预算失败","预算跳过","预算选区","预算受限"]
    for kind in kinds {
        let c=Composer();Composer.fake=c
        let app=TestApp()
        let budget=kind.hasPrefix("预算")
        if budget && kind != "预算跳过"{app.answer="\\n可接受的价格范围？ 不超过 4200 元"}
        var conf:[String:Any]=["v4.privacy":0,"v4.noClarify":!kind.hasPrefix("澄清") && !budget,"v4.preview":false,Profile.general.key:"偏好浅蓝","v4.routing":0,"v4.single":false,"disableProfile3":false,"noHistory":false,"alwaysHistory":true,"historyScope":3]
        d.setVolatileDomain(conf,forName:UserDefaults.argumentDomain)
        let sample=try Delivery("测试",speed:.smart,style:.smart,service:.legacy)
        conf[Disclosure.signature(sample)]=true
        d.setVolatileDomain(conf,forName:UserDefaults.argumentDomain)
        let fragment=budget ? "帮我买一台电脑。" : "请整理学习计划。"
        if budget { c.value=fragment }
        let hasSelection=kind=="预算选区" || kind.hasPrefix("选区") || kind.hasPrefix("参考") || kind=="全文"
        let hasBook=hasSelection || kind=="面板仅草稿" || kind=="Shift" || kind=="单次隔离"
        if hasSelection {
            c.value="外段海星。"+fragment+"间隔。"+fragment+"尾段玫瑰。"
            c.selection=fragment;c.selectedRange=(c.value! as NSString).range(of:fragment)
            app.choice=kind.hasPrefix("参考") ? 3 : kind=="全文" ? 2:1
        }
        if hasBook {
            let book=Notebook(title:"虚构项目",note:"项目翠竹")
            let lib=app.studio.library
            lib.loadFixture(LocalLibrary(books:[book],preferences:["资料偏好百合"]))
            lib.selected=book.id;lib.bind("测试")
        }
        if kind.hasPrefix("澄清") {c.value=kind=="澄清选购" ? "帮我买一台电脑。" : kind=="澄清PPT解释" ? "请解释 PPT 是什么意思。" : "检查这个报价，不代表我是买方。"}
        app.fail=kind=="预算失败" || kind=="选区失败" || kind=="Shift" || kind=="单次隔离"
        if kind=="单次隔离"{app.requestedMode = .isolated}
        var opt=RunOptions.current
        opt.choose(.fixed,rounds:.three)
        if budget || kind=="面板仅草稿" || kind.hasPrefix("澄清"){opt.choose(.none)}
        if kind=="手动勾选" {
            let h=try await Transcript.collect(c,draft:c.value!,options:opt.history,skip:false,speed:.smart,style:.smart)
            var m=TurnMask(h);m.selected=[1];opt.mask=m
        }
        app.trigger(options:opt,draftOnly:kind=="Shift" || kind=="单次隔离")
        app.requestedMode=nil
        await app.running?.value
        let dialogs=app.questions.count
        if kind=="全文" || kind=="选区取消" {c.selectedRange=NSRange(location:0,length:0);c.selection=nil}
        if kind=="选区移位" {c.selectedRange=(c.value! as NSString).range(of:fragment,options:.backwards)}
        if kind=="参考全文再隔离"{conf["v4.privacy"]=1}
        if kind=="预算受限"{conf["blockedTerms3"]="4200"}
        if kind=="上文变动"{c.log="新上文黑松"}
        if kind=="全局关闭上文"{conf["noHistory"]=true}
        if kind.hasPrefix("偏好变化"){conf[Profile.general.key]="偏好粉红";app.deny=kind=="偏好变化取消"}
        d.setVolatileDomain(conf,forName:UserDefaults.argumentDomain)
        if !kind.hasPrefix("澄清"){
            if app.fail {app.fail=false;app.retryFailure()} else {app.trigger(retry:true)}
            await app.running?.value
        }
        let stop=["预算受限","选区取消","选区移位","上文变动","偏好变化取消"].contains(kind) || kind.hasPrefix("澄清")
        var ok=app.captured.count==(stop ? 2:4)
        for (i,body) in app.captured.enumerated(){
            let limited=kind=="预算选区" || kind.hasPrefix("选区") || kind.hasPrefix("参考") || kind=="Shift" || kind=="单次隔离"
            let allowContext = !budget && !limited && kind != "面板仅草稿" && kind != "全文" && !kind.hasPrefix("澄清") && !(kind=="全局关闭上文" && i>=2)
            let allowFull=kind=="全文" || kind=="参考全文" || (kind=="参考全文再隔离" && i<2)
            let flags=[body.contains("外段海星"),body.contains("尾段玫瑰"),body.contains("项目翠竹"),body.contains("资料偏好百合"),body.contains("历史云杉"),body.contains("历史丹桂"),body.contains("偏好浅蓝") || body.contains("偏好粉红")]
            let desired=[allowFull,allowFull,hasBook && !limited,hasBook && !limited,allowContext && kind != "手动勾选",allowContext,!limited]
            if budget && body.components(separatedBy:"4200").count != (kind=="预算跳过" ? 1:2){ok=false}
            if flags != desired || body.contains("新上文黑松"){print("标记不符",kind,i,flags,desired);ok=false}
        }
        if kind.hasPrefix("偏好变化") && app.questions.count != dialogs+1 {ok=false}
        if budget && app.asked != 2 {ok=false}
        if kind.hasPrefix("澄清") && app.asked != (kind=="澄清选购" ? 2:0){ok=false}
        if !ok {problems += 1}
        print(ok ? "PASS":"FAIL",kind,app.captured.count,app.questions.count,app.asked)
    }
    print(kinds.count,"组模拟入口与请求正文，失败",problems)
    // A click may arrive before the next timer tick. No real editor, service, clipboard or clock change.
    let recovery=["失败后换框","失败后换聊","失败后改字","失败后超时","失败后时钟回拨","原稿过期","原稿时钟回拨","原稿有效","待核对过期","待核对时钟回拨"]
    let earlier=problems
    for kind in recovery {
        let c=Composer(); Composer.fake=c
        let app=TestApp()
        var config:[String:Any]=["v4.privacy":0,"v4.noClarify":true,"v4.preview":false,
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
            let age:TimeInterval=kind.hasSuffix("回拨") ? -5 : (kind=="原稿有效" ? 599:600)
            let prior=Revision(before:"请整理我的采买清单。",after:c.value!,
                at:Date().addingTimeInterval(-age),style:.smart,speed:.smart,options:opt)
            if kind.hasPrefix("待核对") {
                app.pending=(nil,prior,["模拟提示"])
                app.previous=Revision(before:"另一份草稿",after:c.value!,at:Date(),style:.smart,speed:.smart)
            } else {app.previous=prior}
            app.trigger(retry:true)
        }
        await app.running?.value
        let pass=kind=="原稿有效"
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
