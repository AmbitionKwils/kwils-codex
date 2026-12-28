from pathlib import Path

from docx import Document
from docx.enum.section import WD_SECTION
from docx.enum.table import WD_TABLE_ALIGNMENT, WD_CELL_VERTICAL_ALIGNMENT
from docx.enum.text import WD_ALIGN_PARAGRAPH
from docx.oxml import OxmlElement
from docx.oxml.ns import qn
from docx.shared import Inches, Pt, RGBColor


OUT = Path("/Users/kwils/Documents/New project/羽毛球智能多视角录像系统_重构计划书.docx")

FONT_CN = "Microsoft YaHei"
FONT_FALLBACK = "Arial"
BLUE = RGBColor(46, 116, 181)
DARK_BLUE = RGBColor(31, 77, 120)
INK = RGBColor(11, 37, 69)
MUTED = RGBColor(95, 104, 116)
LIGHT_BLUE = "E8EEF5"
LIGHT_GRAY = "F2F4F7"
CALLOUT = "F4F6F9"
RISK = RGBColor(155, 28, 28)


def set_run_font(run, size=None, bold=None, color=None, italic=None):
    run.font.name = FONT_CN
    run._element.rPr.rFonts.set(qn("w:ascii"), FONT_FALLBACK)
    run._element.rPr.rFonts.set(qn("w:hAnsi"), FONT_FALLBACK)
    run._element.rPr.rFonts.set(qn("w:eastAsia"), FONT_CN)
    if size is not None:
        run.font.size = Pt(size)
    if bold is not None:
        run.bold = bold
    if italic is not None:
        run.italic = italic
    if color is not None:
        run.font.color.rgb = color


def set_style_font(style, size, color=None, bold=False):
    style.font.name = FONT_CN
    style._element.rPr.rFonts.set(qn("w:ascii"), FONT_FALLBACK)
    style._element.rPr.rFonts.set(qn("w:hAnsi"), FONT_FALLBACK)
    style._element.rPr.rFonts.set(qn("w:eastAsia"), FONT_CN)
    style.font.size = Pt(size)
    style.font.bold = bold
    if color:
        style.font.color.rgb = color


def paragraph_border_bottom(paragraph, color="2E74B5", size="8", space="6"):
    p_pr = paragraph._p.get_or_add_pPr()
    p_bdr = p_pr.find(qn("w:pBdr"))
    if p_bdr is None:
        p_bdr = OxmlElement("w:pBdr")
        p_pr.append(p_bdr)
    bottom = OxmlElement("w:bottom")
    bottom.set(qn("w:val"), "single")
    bottom.set(qn("w:sz"), size)
    bottom.set(qn("w:space"), space)
    bottom.set(qn("w:color"), color)
    p_bdr.append(bottom)


def set_cell_shading(cell, fill):
    tc_pr = cell._tc.get_or_add_tcPr()
    shd = tc_pr.find(qn("w:shd"))
    if shd is None:
        shd = OxmlElement("w:shd")
        tc_pr.append(shd)
    shd.set(qn("w:fill"), fill)


def set_cell_width(cell, width_dxa):
    tc_pr = cell._tc.get_or_add_tcPr()
    tc_w = tc_pr.find(qn("w:tcW"))
    if tc_w is None:
        tc_w = OxmlElement("w:tcW")
        tc_pr.append(tc_w)
    tc_w.set(qn("w:w"), str(width_dxa))
    tc_w.set(qn("w:type"), "dxa")


def set_table_geometry(table, widths_dxa):
    table.alignment = WD_TABLE_ALIGNMENT.LEFT
    table.autofit = False
    tbl_pr = table._tbl.tblPr
    tbl_w = tbl_pr.find(qn("w:tblW"))
    if tbl_w is None:
        tbl_w = OxmlElement("w:tblW")
        tbl_pr.append(tbl_w)
    tbl_w.set(qn("w:w"), str(sum(widths_dxa)))
    tbl_w.set(qn("w:type"), "dxa")

    tbl_ind = tbl_pr.find(qn("w:tblInd"))
    if tbl_ind is None:
        tbl_ind = OxmlElement("w:tblInd")
        tbl_pr.append(tbl_ind)
    tbl_ind.set(qn("w:w"), "120")
    tbl_ind.set(qn("w:type"), "dxa")

    tbl_grid = table._tbl.tblGrid
    if tbl_grid is None:
        tbl_grid = OxmlElement("w:tblGrid")
        table._tbl.insert(1, tbl_grid)
    for child in list(tbl_grid):
        tbl_grid.remove(child)
    for width in widths_dxa:
        grid_col = OxmlElement("w:gridCol")
        grid_col.set(qn("w:w"), str(width))
        tbl_grid.append(grid_col)

    for row in table.rows:
        for idx, cell in enumerate(row.cells):
            set_cell_width(cell, widths_dxa[idx])
            cell.vertical_alignment = WD_CELL_VERTICAL_ALIGNMENT.CENTER
            for p in cell.paragraphs:
                p.paragraph_format.space_after = Pt(2)
                p.paragraph_format.line_spacing = 1.15


def repeat_table_header(row):
    tr_pr = row._tr.get_or_add_trPr()
    tbl_header = OxmlElement("w:tblHeader")
    tbl_header.set(qn("w:val"), "true")
    tr_pr.append(tbl_header)


def set_cell_margins(table, top=80, start=120, bottom=80, end=120):
    tbl_pr = table._tbl.tblPr
    margins = tbl_pr.find(qn("w:tblCellMar"))
    if margins is None:
        margins = OxmlElement("w:tblCellMar")
        tbl_pr.append(margins)
    for m, v in [("top", top), ("start", start), ("bottom", bottom), ("end", end)]:
        node = margins.find(qn(f"w:{m}"))
        if node is None:
            node = OxmlElement(f"w:{m}")
            margins.append(node)
        node.set(qn("w:w"), str(v))
        node.set(qn("w:type"), "dxa")


def add_p(doc, text="", style=None, after=6, before=0, align=None, bold=False, color=None, size=11):
    p = doc.add_paragraph(style=style)
    p.paragraph_format.space_before = Pt(before)
    p.paragraph_format.space_after = Pt(after)
    p.paragraph_format.line_spacing = 1.25
    if align is not None:
        p.alignment = align
    if text:
        r = p.add_run(text)
        set_run_font(r, size=size, bold=bold, color=color)
    return p


def add_heading(doc, text, level=1):
    p = doc.add_paragraph(style=f"Heading {level}")
    p.add_run(text)
    return p


def add_bullet(doc, text):
    p = doc.add_paragraph(style="List Bullet")
    p.paragraph_format.left_indent = Inches(0.375)
    p.paragraph_format.first_line_indent = Inches(-0.188)
    p.paragraph_format.space_after = Pt(4)
    p.paragraph_format.line_spacing = 1.25
    r = p.add_run(text)
    set_run_font(r, size=11)
    return p


def add_number(doc, text):
    p = doc.add_paragraph(style="List Number")
    p.paragraph_format.left_indent = Inches(0.375)
    p.paragraph_format.first_line_indent = Inches(-0.188)
    p.paragraph_format.space_after = Pt(4)
    p.paragraph_format.line_spacing = 1.25
    r = p.add_run(text)
    set_run_font(r, size=11)
    return p


def add_table(doc, headers, rows, widths, header_fill=LIGHT_BLUE):
    table = doc.add_table(rows=1, cols=len(headers))
    table.style = "Table Grid"
    repeat_table_header(table.rows[0])
    for i, h in enumerate(headers):
        cell = table.rows[0].cells[i]
        set_cell_shading(cell, header_fill)
        p = cell.paragraphs[0]
        p.alignment = WD_ALIGN_PARAGRAPH.CENTER
        r = p.add_run(h)
        set_run_font(r, size=10.5, bold=True, color=INK)
    for row in rows:
        cells = table.add_row().cells
        for i, value in enumerate(row):
            p = cells[i].paragraphs[0]
            if len(str(value)) < 12:
                p.alignment = WD_ALIGN_PARAGRAPH.CENTER
            r = p.add_run(str(value))
            set_run_font(r, size=10)
    set_table_geometry(table, widths)
    set_cell_margins(table)
    add_p(doc, "", after=4)
    return table


def add_callout(doc, title, body, fill=CALLOUT):
    table = doc.add_table(rows=1, cols=1)
    table.style = "Table Grid"
    set_table_geometry(table, [9360])
    set_cell_margins(table, top=120, bottom=120, start=180, end=180)
    cell = table.cell(0, 0)
    set_cell_shading(cell, fill)
    p = cell.paragraphs[0]
    r = p.add_run(title)
    set_run_font(r, size=11.5, bold=True, color=INK)
    p.add_run("\n")
    r = p.add_run(body)
    set_run_font(r, size=10.5, color=INK)
    add_p(doc, "", after=3)
    return table


def configure_doc(doc):
    section = doc.sections[0]
    section.page_width = Inches(8.5)
    section.page_height = Inches(11)
    section.top_margin = Inches(1)
    section.bottom_margin = Inches(1)
    section.left_margin = Inches(1)
    section.right_margin = Inches(1)
    section.header_distance = Inches(0.492)
    section.footer_distance = Inches(0.492)

    for style_name in ["Normal", "List Bullet", "List Number"]:
        style = doc.styles[style_name]
        set_style_font(style, 11)
        style.paragraph_format.space_after = Pt(6)
        style.paragraph_format.line_spacing = 1.25
    set_style_font(doc.styles["Title"], 23, RGBColor(0, 0, 0), True)
    set_style_font(doc.styles["Subtitle"], 13.5, MUTED)
    set_style_font(doc.styles["Heading 1"], 16, BLUE, True)
    doc.styles["Heading 1"].paragraph_format.space_before = Pt(18)
    doc.styles["Heading 1"].paragraph_format.space_after = Pt(10)
    set_style_font(doc.styles["Heading 2"], 13, BLUE, True)
    doc.styles["Heading 2"].paragraph_format.space_before = Pt(14)
    doc.styles["Heading 2"].paragraph_format.space_after = Pt(7)
    set_style_font(doc.styles["Heading 3"], 12, DARK_BLUE, True)
    doc.styles["Heading 3"].paragraph_format.space_before = Pt(10)
    doc.styles["Heading 3"].paragraph_format.space_after = Pt(5)

    header = section.header.paragraphs[0]
    header.text = ""
    header.alignment = WD_ALIGN_PARAGRAPH.LEFT
    r = header.add_run("羽毛球智能多视角录像系统 | 重构计划书")
    set_run_font(r, size=9, color=MUTED)

    footer = section.footer.paragraphs[0]
    footer.alignment = WD_ALIGN_PARAGRAPH.RIGHT
    r = footer.add_run("内部规划稿")
    set_run_font(r, size=9, color=MUTED)


def build():
    doc = Document()
    configure_doc(doc)

    add_p(doc, "项目重构计划书", style="Title", after=4, before=14)
    add_p(doc, "羽毛球智能多视角录像与分析系统", style="Subtitle", after=10)
    metadata = [
        ("版本", "V2.0 重构版"),
        ("依据", "原《计划书.pdf》内容、硬件官方规格与产品落地逻辑"),
        ("生成日期", "2026年5月6日"),
        ("文档定位", "给 0 基础团队使用的执行型计划书"),
    ]
    for label, value in metadata:
        p = add_p(doc, after=2)
        r = p.add_run(f"{label}: ")
        set_run_font(r, size=10.5, bold=True, color=INK)
        r = p.add_run(value)
        set_run_font(r, size=10.5, color=INK)
    rule = add_p(doc, "", after=12)
    paragraph_border_bottom(rule)

    add_callout(
        doc,
        "核心修改结论",
        "原计划方向成立，但落地顺序过重。新版将目标收敛为“三步走”：先做稳定多机位录制和回放，"
        "再做半自动高光剪辑，最后在有真实数据后训练 AI 分析模型。这样能降低 0 基础团队的试错成本，"
        "也能更早拿到场馆反馈和商业验证。",
    )

    add_heading(doc, "一、原计划书诊断", 1)
    add_p(
        doc,
        "原计划书已经覆盖市场背景、用户痛点、技术架构、实施阶段、预算、商业模式和风险。它适合做项目介绍，"
        "但还不是一份足够可执行的实施手册。主要问题如下：",
    )
    diagnosis_rows = [
        ("目标过大", "多机位同步、AI 检测、自动剪辑、小程序、App 和商业推广同时推进", "先限定 MVP：2 机位录制、同步回放、手动/半自动标记"),
        ("技术门槛未拆解", "缺少从 0 到 1 的学习路径和验证任务", "按硬件、视频、后端、前端、AI 分层学习"),
        ("预算偏乐观", "相机、镜头、支架、布线、安装、维护、试点损耗未全部纳入", "用低成本验证版和标准试点版两套预算"),
        ("AI 前置过早", "还没有自有数据就规划动作评分、击球力量、落点分析", "先采集可用数据集，再定义 AI 指标"),
        ("合规不足", "视频涉及人脸、未成年人、场馆监控和数据授权", "上线前加入告知、授权、脱敏、删除和权限机制"),
    ]
    add_table(doc, ["问题", "原计划表现", "新版调整"], diagnosis_rows, [1700, 3650, 4010])

    add_heading(doc, "二、重新定义项目目标", 1)
    add_callout(
        doc,
        "新版定位",
        "为羽毛球场馆、教练和业余赛事提供“低成本、少人工、可回放、可分享、可逐步分析”的多视角录像系统。"
        "第一年不追求完整鹰眼能力，而追求稳定、好用、愿意付费的训练和赛事录像体验。",
    )
    add_heading(doc, "目标用户与首批场景", 2)
    add_bullet(doc, "羽毛球馆：通过录像回放、训练套餐和赛事服务增加客单价。")
    add_bullet(doc, "教练/培训机构：用比赛片段做课后复盘，提升续课和转介绍。")
    add_bullet(doc, "业余赛事组织方：低成本保留比赛录像、裁判争议片段和赛后集锦。")
    add_bullet(doc, "个人球友：快速拿到精彩回合，不再花大量时间剪辑。")

    add_heading(doc, "三、MVP 功能边界", 1)
    mvp_rows = [
        ("必须做", "2 台摄像头同步录制；本地存储；网页/小程序查看录像；手动标记精彩片段；按场次管理文件", "能在 1 个场馆连续试用 2 周"),
        ("可以做", "3-4 机位；自动按声音/比分/运动强度切片；教练备注；二维码分享", "提升体验但不阻塞试点"),
        ("暂缓做", "精确落点、击球力量估计、动作评分、全自动导播、云端大规模直播", "等有数据、有用户、有预算后再做"),
    ]
    add_table(doc, ["优先级", "功能", "验收标准"], mvp_rows, [1500, 5200, 2660])

    add_heading(doc, "四、0 基础实现路线", 1)
    add_p(doc, "建议按 12 周完成第一个可演示原型。每周都必须有可运行产物，避免只学习不交付。")
    step_rows = [
        ("第1周", "理解业务与拆分需求", "画出场馆流程、用户旅程、录像文件流转图；明确 MVP 不做什么"),
        ("第2周", "单摄像头采集", "用普通 USB/网络摄像头完成 1080p 录制、命名、保存、播放"),
        ("第3周", "双摄像头采集", "同一电脑或边缘设备同时录制两路视频，记录开始时间和帧率"),
        ("第4周", "同步回放验证", "做一个本地 Web 页面，可并排播放两路视频并用同一时间轴控制"),
        ("第5周", "场馆布线与固定", "完成支架、视角、补光、网络、电源和安全固定测试"),
        ("第6周", "文件管理后端", "用数据库记录场次、球场、用户、视频路径、标记点"),
        ("第7周", "小程序/移动端入口", "实现录像列表、播放、下载/分享二维码的基础入口"),
        ("第8周", "精彩片段标记", "支持用户或工作人员在回放时打点，导出 10-30 秒片段"),
        ("第9周", "半自动切片", "用声音峰值、画面运动量或手动比分键做粗略候选片段"),
        ("第10周", "试点部署", "选择 1 个场馆连续使用，记录故障、用户反馈和愿付费点"),
        ("第11周", "稳定性修复", "解决丢帧、卡顿、命名混乱、权限、删除和存储告警问题"),
        ("第12周", "MVP 复盘", "形成演示视频、报价表、试点报告和下一阶段需求清单"),
    ]
    add_table(doc, ["周期", "任务", "交付物"], step_rows, [1050, 2650, 5660])

    add_heading(doc, "五、0 基础学习清单", 1)
    learning_rows = [
        ("硬件与网络", "摄像头接口、帧率、快门、镜头焦距、PoE/USB、千兆交换机、NAS/SSD、UPS", "能独立搭一套稳定录制环境"),
        ("视频基础", "分辨率、码率、帧率、H.264/H.265、RTSP、FFmpeg、视频切片、同步时间轴", "能录制、转码、裁剪和合并视频"),
        ("后端开发", "Python/Node.js、文件上传、数据库、用户权限、任务队列、日志", "能管理录像和元数据"),
        ("前端/小程序", "HTML/CSS/JavaScript、微信小程序页面、视频组件、二维码分享", "能让用户查看和分享录像"),
        ("计算机视觉", "OpenCV、目标检测、YOLO、姿态估计、标注工具、训练/验证集", "第二阶段再进入，先会标注和评估"),
        ("产品与运营", "用户访谈、试点报价、场馆合作、售后流程、数据授权", "能把技术变成可卖服务"),
    ]
    add_table(doc, ["学习模块", "具体内容", "达到标准"], learning_rows, [1600, 4800, 2960])

    add_heading(doc, "0 基础技术学习路线", 2)
    add_p(
        doc,
        "学习路线不要按“先学完全部理论再开发”的方式推进，而要按项目交付顺序学习。每一阶段都对应一个小作品，"
        "小作品能跑起来后再进入下一阶段。",
    )
    route_rows = [
        (
            "第0阶段：电脑与开发环境",
            "1周",
            "命令行、文件路径、Git、VS Code、Python/Node.js 安装、虚拟环境、依赖管理",
            "会在本机运行脚本；会用 Git 保存版本；能看懂报错并定位日志",
            "完成一个脚本：自动创建录像文件夹并按日期命名",
        ),
        (
            "第1阶段：Python 基础",
            "2周",
            "变量、函数、列表/字典、文件读写、异常处理、JSON、简单数据库 SQLite",
            "能写小工具处理录像元数据；能把场次、球场、文件路径保存成结构化数据",
            "完成一个录像索引工具：扫描文件夹并生成场次列表",
        ),
        (
            "第2阶段：视频处理基础",
            "2周",
            "FFmpeg、OpenCV 入门、摄像头采集、帧率/码率/分辨率、视频裁剪、截图、合并",
            "能从摄像头录制视频；能裁出指定时间段；能理解视频文件为什么卡顿或过大",
            "完成单摄像头录制与 10 秒片段导出",
        ),
        (
            "第3阶段：多摄像头同步",
            "2周",
            "多线程/多进程、时间戳、NTP 校时、启动延迟、丢帧检测、日志记录",
            "能同时录制两路视频并记录开始时间；能判断两路视频是否明显错位",
            "完成双摄像头同步录制演示",
        ),
        (
            "第4阶段：Web 后端",
            "2周",
            "FastAPI/Express、REST API、文件服务、用户/场次/视频表、权限、日志",
            "能通过网页请求录像列表；能新增、删除、查询场次；能控制视频访问权限",
            "完成本地录像管理后台 API",
        ),
        (
            "第5阶段：前端与回放",
            "2周",
            "HTML/CSS/JavaScript、video 标签、时间轴控制、并排播放、响应式页面",
            "能在浏览器中并排播放两路视频，并用同一按钮控制播放/暂停/跳转",
            "完成双视角同步回放网页",
        ),
        (
            "第6阶段：微信小程序",
            "2周",
            "小程序页面、组件、网络请求、登录、二维码、视频播放、上传/下载限制",
            "能让用户在手机端查看录像列表、播放视频、分享链接或二维码",
            "完成小程序 MVP：录像列表 + 播放页",
        ),
        (
            "第7阶段：工程化与部署",
            "2周",
            "Linux 基础、Docker、服务自启动、日志轮转、磁盘告警、备份、局域网部署",
            "能把系统部署到场馆电脑或边缘设备；断电重启后服务能恢复",
            "完成场馆试点部署包和运维检查表",
        ),
        (
            "第8阶段：AI 入门",
            "4周",
            "数据标注、训练集/验证集、YOLO、OpenCV 跟踪、模型评估、误检/漏检分析",
            "能训练或微调一个简单目标检测模型；能用真实场馆视频评估准确率",
            "完成羽毛球/球员检测 Demo，不承诺商业准确率",
        ),
        (
            "第9阶段：AI 产品化",
            "4周+",
            "高光候选、运动强度分析、姿态估计、报告生成、人工校正、模型版本管理",
            "能把 AI 输出变成可解释、可人工修正的功能，而不是只展示模型结果",
            "完成半自动高光剪辑和基础训练报告",
        ),
    ]
    add_table(doc, ["阶段", "建议时长", "学习内容", "掌握标准", "项目练习"], route_rows, [1550, 900, 2700, 2200, 2010])

    add_heading(doc, "学习顺序与避坑原则", 2)
    add_bullet(doc, "先学能支撑 MVP 的内容：Python、视频处理、双摄像头录制、Web 回放。AI 放在真实数据采集之后。")
    add_bullet(doc, "不要一开始学习复杂深度学习理论。先会标注数据、跑通开源模型、看懂评估指标，再谈训练优化。")
    add_bullet(doc, "不要先开发 App。0 基础阶段先做本地 Web，网页跑通后再封装小程序入口。")
    add_bullet(doc, "每学一个模块都要产出一个可演示小作品，否则很容易变成碎片化学习。")
    add_bullet(doc, "每周保留一次复盘：记录学会了什么、卡在哪里、下一周交付什么。")

    add_heading(doc, "六、建议技术架构", 1)
    add_p(
        doc,
        "新版架构采用“边缘录制优先、云端/AI 后置”的原则。这样即使网络不稳定，场馆也能完成核心录像服务。",
    )
    arch_rows = [
        ("采集层", "2-4 台固定摄像头、支架、补光、电源保护", "初期优先 2 台，先验证视角和稳定性"),
        ("边缘层", "Mini PC / Jetson / 高性能主机，负责录制、转码、切片、缓存", "不建议一开始把 AI 全压到边缘设备"),
        ("数据层", "本地 SSD/NAS + 元数据库 + 定期备份", "录像文件和业务数据分开管理"),
        ("应用层", "Web 管理台 + 小程序用户端", "MVP 先 Web，稳定后接小程序"),
        ("AI 层", "检测、跟踪、姿态估计、高光候选、报告生成", "基于试点数据逐步训练和评估"),
    ]
    add_table(doc, ["层级", "组成", "实施建议"], arch_rows, [1400, 4100, 3860])

    add_heading(doc, "七、硬件与预算重构", 1)
    add_p(
        doc,
        "官方资料显示，Basler acA1300-75gm 为 1.3MP、88fps GigE 工业相机；NVIDIA Jetson Orin Nano Super "
        "Developer Kit 公开规格为最高 67 TOPS、开发套件价格约 249 美元。原计划中“每台相机推荐 150fps 以上”"
        "与所列 Basler 型号的 88fps 存在不一致，采购前必须重新验证帧率、视角和光照是否满足羽毛球识别需求。",
    )
    budget_rows = [
        ("低成本验证版", "2 台 1080p60 网络/运动相机 + Mini PC + 1TB SSD + 支架布线", "6000-12000 元", "验证录制、回放、试点付费意愿"),
        ("标准试点版", "2-3 台工业/高帧率相机 + Jetson 或小型工作站 + 2TB SSD/NAS + UPS", "18000-35000 元", "验证稳定部署和半自动剪辑"),
        ("产品化版", "3-4 台高帧率相机 + 标定套件 + 边缘 GPU + NAS + 运维监控", "40000 元以上", "多场馆复制与 AI 分析"),
    ]
    add_table(doc, ["版本", "配置", "粗略预算", "适用阶段"], budget_rows, [1450, 4300, 1600, 2010])

    add_heading(doc, "八、商业化路径", 1)
    add_bullet(doc, "第一阶段卖服务，不急着卖硬件：按场次、按月或按赛事套餐收费，快速验证用户愿付费。")
    add_bullet(doc, "第二阶段做场馆合作：设备可租赁，场馆用训练包、赛事包、会员权益回收成本。")
    add_bullet(doc, "第三阶段做 SaaS 订阅：录像管理、云备份、AI 报告、教练点评、品牌活动素材。")
    add_bullet(doc, "定价先简单：基础录像包、训练复盘包、赛事集锦包三档即可，避免早期定价体系过复杂。")

    add_heading(doc, "九、风险与规避清单", 1)
    risk_rows = [
        ("同步失败", "多机位时间轴错位，回放体验差", "统一时间戳、固定启动流程、试点前做 30 分钟连续同步测试", "高"),
        ("丢帧/卡顿", "视频不可用或精彩瞬间丢失", "降低码率、分盘写入、监控 CPU/GPU/磁盘占用、保留原始日志", "高"),
        ("光照不足", "羽毛球小且快，识别和回放都受影响", "现场测光，使用高速快门，必要时补光，先不要承诺精确 AI", "高"),
        ("AI 指标虚高", "演示能跑，真实场馆不准", "用真实场馆数据建验证集，明确准确率、召回率、延迟指标", "高"),
        ("隐私合规", "人脸、未成年人、比赛录像授权不清", "张贴告知，用户授权，后台删除机制，默认本地存储与权限隔离", "高"),
        ("预算失控", "支架、线材、安装、售后、备机被低估", "预算预留 20%-30% 缓冲，硬件先租/借/低配验证", "中"),
        ("用户不愿用", "功能复杂、回放慢、找不到片段", "MVP 只做录像列表、时间轴、标记、分享，现场观察使用行为", "中"),
        ("商业复制困难", "每个场馆环境不同，部署成本高", "形成标准安装清单、视角模板、验收表和远程运维脚本", "中"),
    ]
    add_table(doc, ["风险", "影响", "规避动作", "优先级"], risk_rows, [1550, 2500, 4100, 1210])

    add_heading(doc, "十、阶段验收标准", 1)
    acceptance_rows = [
        ("MVP 原型", "连续录制 2 小时无崩溃；双路同步误差可接受；用户能扫码查看录像", "第12周"),
        ("试点版", "1 个场馆运行 1 个月；产生 50 场以上录像；至少 10 名真实用户反馈", "第6个月"),
        ("AI 增强版", "自动候选片段召回率可量化；误剪可人工修正；生成训练复盘报告", "第12个月"),
        ("商业复制版", "安装可标准化；售后问题可远程定位；完成 3 个以上付费场馆", "第18-24个月"),
    ]
    add_table(doc, ["阶段", "验收标准", "建议时间"], acceptance_rows, [1900, 5600, 1860])

    add_heading(doc, "十一、下一步行动清单", 1)
    add_number(doc, "本周内：确定第一家试点场馆，拍摄场地平面图，确认电源、网络和安装位置。")
    add_number(doc, "7 天内：用两台普通摄像头完成本地双路录制演示，不采购昂贵硬件。")
    add_number(doc, "14 天内：完成本地 Web 回放页面，支持并排播放和简单打点。")
    add_number(doc, "30 天内：完成一次真实比赛录制，拿到用户反馈和第一版报价。")
    add_number(doc, "60 天内：根据反馈决定是否升级工业相机、Jetson 或 NAS，而不是凭想象采购。")

    add_heading(doc, "参考来源与核验说明", 1)
    add_p(
        doc,
        "本计划基于用户提供的原《计划书.pdf》重构，并核验了部分硬件公开规格。市场规模与行业数据仍建议在融资、采购或正式商业计划书版本中再次更新。",
        size=10.5,
    )
    refs = [
        "NVIDIA Jetson Orin Nano Super Developer Kit 官方页面：最高 67 TOPS，开发套件约 249 美元。https://www.nvidia.com/en-us/autonomous-machines/embedded-systems/jetson-orin/nano-super-developer-kit/",
        "Basler acA1300-75gm 官方页面：1.3MP，88fps，GigE 工业相机。https://www.baslerweb.com/en/shop/aca1300-75gm/",
        "原计划书引用的公开市场与案例资料：羽毛球行业规模、AI+体育趋势、Spyrosoft 羽毛球视觉案例等。",
    ]
    for ref in refs:
        add_bullet(doc, ref)

    doc.core_properties.title = "羽毛球智能多视角录像系统重构计划书"
    doc.core_properties.subject = "0 基础实施路线、学习清单、风险规避与商业化计划"
    doc.core_properties.author = "Codex"
    doc.save(OUT)
    print(OUT)


if __name__ == "__main__":
    build()
