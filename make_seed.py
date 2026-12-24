#!/usr/bin/env python3
# 生成 App 内置种子数据（内容取自 2026-12-23 23:00 档已核实批次）
import json, os

BASE = os.path.dirname(os.path.abspath(__file__))
DATE = "2026-12-23 23:00:00+08"


def sec(h2, items):
    out = f"<h2>{h2}</h2>"
    for t, body, url in items:
        out += f"<h3>{t}</h3><p>{body}"
        if url:
            out += f'<a href="{url}"></a>'
        out += "</p>"
    return out


today = sec("一、国内·社会要闻", [
    ("山西运城新绛县一厂区发生爆炸",
     "12月23日22时许，新绛县一厂区发生爆炸，现场有较大火势与浓烟，周边多栋建筑窗户被震碎，消防已调集力量增援；企业信息、爆炸原因与人员伤亡暂无权威通报。（央视新闻，12月23日）",
     "https://news.qq.com/rain/a/20261223A0IQ7200"),
    ("中央政治局常委会会议部署会宁抗震救灾",
     "12月22日，中央政治局常委会召开会议研究部署甘肃会宁地震抗震救灾，要求全力搜救失联人员、妥善安置受灾群众、尽快恢复基础设施。（新华社，12月23日）",
     "http://m.163.com/news/article/LESB8GC10001899O.html"),
    ("浏阳烟花爆炸事故调查报告公布",
     "事故调查报告公布：3名中管干部被问责，37人被立案，73名公职人员被追责问责，暴露出违规生产、监管缺位等问题。（中国政府网，12月23日）",
     "https://www.gov.cn/lianbo/"),
    ("全国快递年业务量首次突破2000亿件",
     "国家邮政局数据显示，2026年全国快递业务量突破2000亿件，连续多年稳居世界第一，日均处理量再创新高。（中国邮政快递报，12月23日）",
     "https://www.zgm.cn/content/6b2b133a84c4a"),
    ("神舟二十三号乘组首次公开亮相",
     "神舟二十三号乘组与首名外籍航天员齐尚·阿里首次亮相，返回地面仅24天，创下中国航天员乘组亮相最快纪录。（央视新闻，12月23日）",
     "https://m.shaoxing.com.cn/p/3485733.html"),
    ("“陕北版孙小果案”主犯郭二娃被执行死刑",
     "经最高人民法院核准，主犯郭二娃于12月23日被执行死刑，该案因多次减刑、保外就医争议引发广泛关注。（央视新闻，12月23日）",
     "https://m.shaoxing.com.cn/p/3485739.html"),
    ("荆州丹水河污染事件25人被追责",
     "丹水河污染事件调查处理结果公布，25名责任人被追责问责，涉事企业被处罚并限期整改。（央视新闻，12月23日）",
     "https://m.shaoxing.com.cn/p/3485771.html"),
    ("资阳“课堂分馒头停学一个月”官方通报",
     "针对网传学生因课堂分发馒头被停学一个月，当地教育部门通报调查情况并作出处理，要求规范学校管理。（四川观察，12月23日）",
     "https://m.shaoxing.com.cn/p/3485691.html"),
])

today += sec("二、绍兴本地新闻", [
    ("市委常委会召开会议",
     "12月23日下午，市委常委会召开会议，研究部署安全生产、经济运行与年末重点工作。（绍兴日报，12月23日）",
     "https://m.shaoxing.com.cn/p/3485752.html"),
    ("市长吴登芬赴越城、柯桥、诸暨督导安全整改",
     "12月23日，市长吴登芬带队赴越城区、柯桥区、诸暨市督导安全生产问题整改，要求举一反三、闭环销号。（绍兴日报，12月23日）",
     "https://m.shaoxing.com.cn/p/3485753.html"),
    ("25日起强冷空气影响，26—28日最低-3℃",
     "市气象台发布预报：25日起强冷空气南下，26日至28日早晨最低气温降至-3℃左右，气象台明确本轮不下雪，需防道路结冰与低温冻害。（绍兴气象，12月23日）",
     "https://m.shaoxing.com.cn/p/3485669.html"),
    ("疾控中心提示心脑血管疾病高发",
     "市疾控中心提示，低温天气心脑血管疾病进入高发期，老年人及慢病患者注意保暖、规律服药、避免清晨户外剧烈活动。（绍兴疾控，12月23日）",
     "https://m.shaoxing.com.cn/p/3485732.html"),
    ("上虞驿亭镇河道黑臭问题属地处置",
     "针对群众反映上虞区驿亭镇河道黑臭，属地已组织排查溯源并开展清淤、截污等处置，后续将跟踪整改成效。（越牛新闻，12月23日）",
     "https://m.shaoxing.com.cn/p/3485731.html"),
    ("“花开富贵”养老骗局5.6万元，取现嫌疑人南京落网",
     "越城警方通报一起“花开富贵”养老投资骗局，涉案5.6万元，负责取现的嫌疑人在南京落网，案件正在进一步侦办。（越城公安，12月23日）",
     "https://m.shaoxing.com.cn/p/3485773.html"),
])

apple = sec("一、苹果公司动态", [
    ("iOS 27.3.1 修复备份漏洞，已被在野利用",
     "苹果12月21日发布 iOS 27.3.1，修复 MobileBackup 组件漏洞 CVE-2026-145459：恶意 SQLite 备份文件可致任意代码执行，苹果称“可能被用于针对特定个人的极复杂攻击”，美国 CISA 已将其列入已知被利用漏洞目录；漏洞由 OpenAI 的 Maddie Stone 与 Citizen Lab 的 Bill Marczak 报告，影响 iPhone 11 及更新机型。（Forbes，12月23日）",
     "https://www.forbes.com.au/news/innovation/apple-iphone-flaw-extremely-sophisticated-attack/"),
    ("iPhone XS/XS Max/XR 获 iOS 18.7.13，老 iPad 获 iPadOS 26.7.5",
     "同日老设备获得更新，修复 CVE-2026-114015（特权网络位置可拦截流量），但不包含备份漏洞修复。（Apple 支持文档，12月21日）",
     "https://support.apple.com/zh-cn/127035"),
    ("iOS 26 停更疑云，官方未证实",
     "iOS 26 最新公开版本仍为11月9日的 26.7.3；12月14日公告曾列出 26.7.4，12月16日又删除 iPhone 表述，是否停止 iOS 26 功能更新官方未证实。（科技媒体汇总，12月23日）",
     "https://news.mynavi.jp/techplus/article/20261223-5589493/"),
    ("Apple 智能中国落地第二周",
     "Apple 智能已在国行设备上线（iOS/iPadOS/macOS 27.3），端侧模型约占 7GB 存储，Siri、写作工具、视觉智能接入通义千问能力。（苹果中国新闻室，12月23日）",
     "https://www.apple.com.cn/newsroom/2026/12/apple-intelligence-features-are-available-to-users-in-china/"),
])

tesla = sec("二、特斯拉公司动态", [
    ("首名私人 Cybercab 车主按计划今日提车",
     "首名私人 Cybercab 车主 Matt Holm 按计划于当地12月23日提车：车辆自行驶抵交接点、工作人员办理文件；售价29,990美元＋299美元/月订阅，受 Robotaxi 电子围栏限制、不得商用。截至北京时间23时，特斯拉未官宣交付完成。（eletric-vehicles，12月23日）",
     "https://eletric-vehicles.com/tesla/tesla-cybercab-set-to-drive-itself-to-first-private-buyers-on-dec-23/"),
    ("得州单日新增416辆 Cybercab，Robotaxi 车队达2862辆",
     "得州 DMV 登记显示，Robotaxi LLC 授权车辆由2446辆增至2862辆，单日新增416辆为历来最大，其中 Cybercab 2128 辆、Model Y 734 辆，新增车辆全部为2027款。（eletric-vehicles，12月23日）",
     "https://eletric-vehicles.com/tesla/tesla-adds-record-416-cybercabs-in-texas-in-a-day-fleet-hits-2862/"),
    ("中国“特从容”促销进入倒计时",
     "特斯拉中国促销截至12月31日：Model 3 尾款减1万元、首付3.99万元起；增强版自动辅助驾驶（EAP）未恢复销售，特斯拉中国对 FSD 许可进展回应“没有相关信息”。（特斯拉中国，12月23日）",
     "https://www.tesla.cn/campaign/sales-promo-overview"),
])

hw3 = sec("三、特斯拉国内 HW3.0 辅助驾驶推送追踪", [
    ("国内推送状态：仍未向 HW3.0 开放",
     "中国大陆“特斯拉辅助驾驶（FSD Supervised）”仅对 AI4 的十款配置按生产日期划线开放，HW3.0（AI3）与 Model Y L 不在适配清单内，官方未给出时间表（未公布）。",
     "https://www.tesla.cn/support/tesla-assisted-driving"),
    ("6.4万元买断套件：HW3 仍显示“待推出”",
     "Tesla App 与官网中，HW3 车主的6.4万元辅助驾驶套件仍为“待推出，不在可开通清单”，无订阅选项、EAP 未恢复、补差价方案未公布（未确认）。",
     "https://www.tesla.cn/support/tesla-assisted-driving"),
    ("海外对照：澳新已向 AI3 推送 v14 Lite",
     "12月18日 Tesla Australia and New Zealand 宣布 FSD v14 Lite 已向 Model 3/Model Y 的 AI3 车主推送，为 AI3 首次获得 FSD；假日更新 2026.44.25 已大规模覆盖 HW3 与非 FSD 的 HW4，但不含 FSD；V15 及以上版本仍仅限 AI4。（carsauce，12月19日）",
     "https://carsauce.com/news/tesla-fsd-v14-lite-hw3-model-3-model-y-australia-rollout"),
    ("马斯克与官方表态：权益转移已结束、改装未公布",
     "12月3日马斯克对“折价转 HW4”的提问回答“Yes”，但无金额、起始日与资格；美国支持页12月19日仍写明 HW3→HW4 权益转移已于2026年3月31日结束，付费硬件改装与退款方案未公布（未确认）。",
     "https://trendytechtribe.com/evs/tesla-hw3-future-retrofits"),
    ("对 2019 款 Model 3 的实际结论",
     "仍不可开通 FSD Supervised，不建议再追加付费。应盯四个先行信号：Tesla App 由“待推出”变“可开通”、适配清单出现2023年10月前生产的 Model 3、上线订阅或硬件改装入口、权益转移细则或补偿方案公布。本期结论：今日无新增，维持上次结论。",
     "https://m.weibo.cn/detail/5379280021492464"),
])

summary_sec = sec("四、本期总结", [
    ("本期总结",
     "苹果侧重点是安全：备份漏洞已确认在野利用，iPhone 11 及更新机型应尽快升级 iOS 27.3.1，老设备更新不含该修复需注意。特斯拉侧重点是 Cybercab 私人交付起步与中国促销倒计时；HW3.0 老车主仍无进展，海外 AI3 获 v14 Lite 只是参照，不等于国内开放。",
     ""),
])

ukraine = sec("【SuriyakMaps】", [
    ("今日无更新",
     "SuriyakMaps 电报频道（t.me/s/suriyak_maps）连续多日连接超时，今日未能取到新图与新帖，本期该节记“今日无更新”，未以第三方内容替代。",
     "https://t.me/s/suriyak_maps"),
])
ukraine += sec("【Rybar/渔夫】", [
    ("22日日终综述（12月23日20:02）",
     "普列奥布拉任斯基大桥多次被打击、克列缅丘格克留科夫大桥被“丹-T”击中，扎波罗热与哈尔科夫变电站遭袭；乌军 FP-7 打击赫尔松度假基地。（RYBAR_渔夫微博，12月23日）",
     "https://www.sina.cn/media/8010652525"),
    ("乌前外长：袭俄已难提振民心（19:36）",
     "乌克兰前外长对 BBC 表示，对俄境内目标的袭击已难以提振国内民心，社会疲劳感上升。（RYBAR_渔夫微博，12月23日）",
     "https://www.sina.cn/media/8010652525"),
    ("委内瑞拉 Siembra Minera 金矿引发12亿美元诉讼（19:00）",
     "委内瑞拉 Siembra Minera 金矿项目引发12亿美元国际诉讼，涉及外资与主权资产争议。（RYBAR_渔夫微博，12月23日）",
     "https://www.sina.cn/media/8010652525"),
    ("地缘与欧洲动态：波兰“欧洲之盾”、日本增军费（17:42）",
     "西科尔斯基将部分责任归于拜登与星链；波兰推进“欧洲之盾”；日本提高军费并在北海道部署导弹；韩国卡住乌克兰 FP-9 生产相关环节。（RYBAR_渔夫微博，12月23日）",
     "https://www.sina.cn/media/8010652525"),
])

strait = sec("一、岛内要闻", [
    ("岛内秋祭白色恐怖死难者，呼吁推进统一",
     "台湾地区秋祭白色恐怖时期死难者活动举行，参与者呼吁正视历史、推进两岸统一。（央视新闻，12月23日）",
     "http://www.chinaview.cn/20261223/ba63891e43114478819919413fa30149/c.html"),
])
strait += sec("二、两岸关系/政治", [
    ("国台办回应美方“不支持台湾地区领导人的想法和行动”",
     "国台办12月23日例行发布会，发言人张晗回应美方相关表态，要求民进党彻底放弃“倚美谋独”。（央视新闻，12月23日）",
     "http://m.toutiao.com/group/7722364480457294390/"),
    ("就日本新版“安保三文件”提出严正交涉",
     "国台办就日本新版“安保三文件”涉台内容提出严正交涉，敦促日方恪守一个中国原则。（人民网，12月23日）",
     "http://tw.people.com.cn/GB/43949/463056/index.html"),
    ("以澳门回归27年实践阐释“一国两制”",
     "国台办表示澳门回归27年“一国两制”实践是最佳方式范例，乐见围绕“两制”台湾方案开展研讨。（新华网，12月23日）",
     "http://www3.xinhuanet.com/tw/"),
])
strait += sec("三、经贸/文化交流", [
    ("两岸服务业优势互补、合作共赢",
     "国台办表示两岸服务业各具优势、互补性强，支持两岸业界深化交流合作。（国台办微博，12月23日）",
     "https://m.weibo.cn/detail/5379317791459699"),
])
strait += sec("本期总结", [
    ("本期总结",
     "本期主线是国台办例行发布会：对外回应美方表态与日本安保文件，对内以澳门“一国两制”实践为参照，释放“倚美谋独”不可行的信号；经贸层面强调服务业互补。",
     ""),
])

santi = sec("一、《三体短篇集：平行之境》今日开播", [
    ("B站独家11:00上线，每周三更新",
     "《三体短篇集：平行之境》12月23日11时在 B 站独家开播，每周三更新；由 B站、三体宇宙出品，万维猫联合出品，开发约三年。六集分别为《一天》《最后的瓦良格人》《火鸡科学家》《猎手》《给魏莱的一封信》《弥望塔》，王裕仁、孔佑阳、袁智超执导。（中新网，12月23日）",
     "http://news.qq.com/rain/a/20261223A0I8QD00"),
])
santi += sec("二、网飞《三体》第二季", [
    ("全新中字预告今晚发布，定档2027年1月14日",
     "网飞《三体》第二季于12月23日23时06分放出全新中字预告，定档2027年1月14日16时上线。（微博，12月23日）",
     "https://m.weibo.cn/detail/5379425190282472"),
])
santi += sec("三、《流浪地球3》", [
    ("定档2027年大年初一，12月9日已发“蚂蚁”片段",
     "《流浪地球3》定档2027年2月6日（大年初一），12月9日发布5分55秒“蚂蚁”片段，今日无新物料。（四川新闻网，12月9日）",
     "http://scnews.newssc.org/system/20261209/001660150.html"),
])
santi += sec("四、其他项目", [
    ("腾讯《黑暗森林》《大史》与张艺谋电影版",
     "腾讯《三体：黑暗森林》《大史》剧集与张艺谋电影版今日均无新官宣。",
     "https://tags.sina.com.cn/tv_santi"),
])

stream = sec("一、Netflix", [
    ("《后来，有个克里夫》上线",
     "大卫·芬奇执导、塔伦蒂诺编剧，皮特饰演1977年的 Cliff Booth，12月23日上线。（WayneSan，12月23日）",
     "https://waynesan.com/"),
    ("波兰电影《复仇大计》上线",
     "波兰新片《复仇大计》同日上线。",
     "https://www.espinof.com/estrenos/estrenos-23-diciembre-series-peliculas-documentales-netflix-prime-video-hbo-max-disney-plus-movistar-plus-filmin"),
])
stream += sec("二、Disney+ / Hulu / Prime Video", [
    ("Disney+《扭曲仙境》S2“Episode of Savanaclaw”",
     "第二季新集上线。",
     "https://www.espinof.com/estrenos/estrenos-23-diciembre-series-peliculas-documentales-netflix-prime-video-hbo-max-disney-plus-movistar-plus-filmin"),
    ("Hulu《伦敦只有谋杀》S6E5、Prime《贵族高中》S3 第5—6集",
     "《伦敦只有谋杀》第六季第5集、《贵族高中》第三季第5—6集、《野兽游戏》第三季第4—5集同日更新。",
     "https://www.espinof.com/estrenos/estrenos-23-diciembre-series-peliculas-documentales-netflix-prime-video-hbo-max-disney-plus-movistar-plus-filmin"),
])
stream += sec("三、国内平台", [
    ("爱奇艺《红纸伞·渡魂篇》等上线",
     "《红纸伞·渡魂篇》（林野、阿禾取七魄）及《她是谁》《山海异兽录》更新。",
     "https://m.weibo.cn/detail/5378601623225826"),
])
stream += sec("四、明日预告", [
    ("12月24日、25日档期",
     "24日：Netflix《艾米丽在巴黎》第六季最终季、《不完整的我们》、《加布里埃尔·伊格莱西亚斯：孤星弗拉菲》；25日：Max 剧版《哈利·波特与魔法石》前两集（共8集，每周日更新）、Netflix《Mission: Cross 2》。",
     "https://m.weibo.cn/detail/5378601623225826"),
])

mac = sec("一、今日新开源的 macOS 项目", [
    ("blood-computer-use（11★）",
     "提供 MCP / CLI / C 库三种方式，让 AI 在后台操作 Mac 应用，适合做自动化代理的接入层。",
     "https://github.com/robzilla1738/blood-computer-use"),
    ("IamBoss（7★）",
     "把 Codex 会话变成像素画界面，并带 token 计费统计，偏趣味与成本可视化。",
     "https://github.com/yoonaling520/IamBoss"),
    ("op-nova（6★）",
     "用 Rust 写的 AI 游戏引擎，面向 AI 驱动的游戏原型开发。",
     "https://github.com/ZSeven-W/op-nova"),
    ("DP855（6★）",
     "Apple Silicon 设备更换屏幕后的绑定工具，解决换屏后亮度、原彩等异常。",
     "https://github.com/b1liboba/DP855"),
    ("MacPulse（4★）",
     "菜单栏实时显示 CPU、内存与风扇转速的小工具。",
     "https://github.com/dungbeo1997vn/MacPulse"),
    ("Papack（4★）",
     "应用搬家与清理工具，用于卸载后残留整理。",
     "https://github.com/SSStingg/Papack"),
    ("SingBar（3★）",
     "SwiftUI 写的 sing-box 菜单栏客户端。",
     "https://github.com/Mereithhh/SingBar"),
    ("hidpi-helper（1★）",
     "为外接显示器开启 2× HiDPI 缩放的命令行小工具。",
     "https://github.com/shihubushiyu/hidpi-helper"),
])
mac += sec("二、版本与 Homebrew", [
    ("Homebrew 今日无可信新 cask",
     "本期未取到可信的当日新增 cask 快照，正文不列包名，避免误报。",
     "https://github.com/search?q=topic%3Amacos+created%3A%3E2026-12-22"),
])

ios = sec("一、本体限免", [
    ("Idyoma — 外语学习（$36.91 → 免费）",
     "通过真实语料与母语者内容学外语，内购终身版限免，原价较高，本期最值得收的一款。（AppCompare，12月23日）",
     "https://apps.apple.com/cn/app/id1236608549"),
    ("Lysoniq（$12.30 → 免费）",
     "音频/音乐类工具，本体限免。（AppCompare，12月23日）",
     "https://apps.apple.com/cn/app/id6746699177"),
    ("Keepr（$9.99 → 免费）",
     "信息收藏与整理工具，Pro 终身内购限免。（AppCompare，12月23日）",
     "https://apps.apple.com/cn/app/id6805253423"),
])
ios += sec("二、内购限免 / 冰点", [
    ("化学家 CHEMIST（$8.99 → 免费）",
     "化学学习与元素查询工具，内购限免。",
     "https://apps.apple.com/cn/app/id440666387"),
    ("生命 LIFE（$4.99 → 免费）",
     "生物/生命科学类科普应用，内购限免。",
     "https://apps.apple.com/cn/app/id1039733201"),
    ("Simple 一次性相机（$1.99 → 免费）",
     "模拟一次性相机的拍照应用，本体限免。",
     "https://apps.apple.com/cn/app/id1328542233"),
    ("纬图 GeoZine（$2.99 → 免费）",
     "地图与地理可视化工具，Pro 内购限免。",
     "https://apps.apple.com/cn/app/id6821007455"),
])
ios += sec("三、说明", [
    ("限免随时结束，以 App Store 页面为准",
     "本期另有一款聚合页标注“地球3D｜超真实的星球”为限免，但国区实际售价仍为98元，已剔除；所有价格均经国区接口复核。",
     "https://zw.applecompare.com/free?type=all"),
])

ITEMS = [
    ("today-news", "今日要闻汇总",
     "国内：山西新绛厂区爆炸、会宁抗震救灾部署、浏阳烟花事故问责、快递破2000亿件、神二十三乘组亮相、郭二娃伏法。绍兴：市委常委会、市长督导安全整改、强冷空气-3℃、河道黑臭与养老骗局处置。",
     today, "https://news.qq.com/rain/a/20261223A0IQ7200", "央视新闻"),
    ("tesla-apple", "苹果和特斯拉最新动态汇总",
     "苹果：iOS 27.3.1 修备份漏洞且已被在野利用，CISA 列入目录；老设备更新不含该修复。特斯拉：首名私人 Cybercab 今日提车、得州单日新增416辆；HW3.0 国内仍未开放，今日无新增。",
     apple + tesla + hw3 + summary_sec, "https://www.forbes.com.au/news/innovation/apple-iphone-flaw-extremely-sophisticated-attack/", "Forbes"),
    ("ukraine-war", "苏里亚克地图和渔夫最新动态汇总",
     "SuriyakMaps 频道连接超时，今日无更新；渔夫12月23日多条：22日日终综述、乌前外长谈袭俄效果、委内瑞拉金矿诉讼、波兰“欧洲之盾”与日本增军费。",
     ukraine, "https://www.sina.cn/media/8010652525", "RYBAR_渔夫"),
    ("cross-strait", "海峡两岸最新动态汇总",
     "国台办12月23日发布会：回应美方表态、就日本新版“安保三文件”严正交涉、以澳门回归27年实践阐释“一国两制”、强调两岸服务业互补；岛内秋祭呼吁推进统一。",
     strait, "http://www3.xinhuanet.com/tw/", "新华网"),
    ("santi", "刘慈欣影视最新动态汇总",
     "《三体短篇集：平行之境》今日11时B站独家开播、每周三更新；网飞《三体》S2 今晚发布新中字预告、定档2027年1月14日；《流浪地球3》定档2027大年初一，今日无新。",
     santi, "http://news.qq.com/rain/a/20261223A0I8QD00", "中新网"),
    ("streaming-movies", "流媒体电影上新动态汇总",
     "12月23日：Netflix《后来，有个克里夫》与波兰片《复仇大计》、Disney+《扭曲仙境》S2、Hulu《伦敦只有谋杀》S6E5、Prime 两部剧集更新；国内爱奇艺《红纸伞·渡魂篇》等；24—25日有《艾米丽在巴黎》最终季与剧版《哈利·波特》。",
     stream, "https://waynesan.com/", "WayneSan"),
    ("mac-oss", "Mac免费开源软件上新动态汇总",
     "12月23日新建 macOS 仓库50个，本期选8个：blood-computer-use、IamBoss、op-nova、DP855、MacPulse、Papack、SingBar、hidpi-helper；Homebrew 今日无可信新 cask。",
     mac, "https://github.com/search?q=topic%3Amacos+created%3A%3E2026-12-22", "GitHub"),
    ("ios-free-apps", "iOS每日应用限免汇总",
     "今日国区限免7款：Idyoma 外语学习（原36.91美元）、Lysoniq、Keepr、化学家CHEMIST、生命LIFE、Simple 一次性相机、纬图GeoZine，多为内购限免，下载前以页面为准。",
     ios, "https://zw.applecompare.com/free?type=all", "AppCompare"),
]

out = []
for cat, title, summary, content, url, name in ITEMS:
    out.append({
        "id": f"seed-{cat}",
        "category": cat,
        "title": title,
        "summary": summary,
        "content": content,
        "sourceUrl": url,
        "publishDate": DATE,
        "sourceName": name,
    })

path = os.path.join(BASE, "Resources", "seed.json")
with open(path, "w", encoding="utf-8") as f:
    json.dump(out, f, ensure_ascii=False, indent=2)
print("written", path, os.path.getsize(path), "bytes, items:", len(out))
for it in out:
    print(it["category"], len(it["content"]), len(it["summary"]))
