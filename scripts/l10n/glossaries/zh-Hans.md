# OpenShape 3D 术语表 — 简体中文 (zh-Hans)

适用范围：iOS / iPadOS / macOS App、Web App、网站。同一英文术语始终使用同一中文术语。

## 约定

- 称呼用“你”，不用“您”（Apple 简体中文风格）。
- 手势与输入：tap 轻点，drag 拖移，click 点按，Shift-click 按住 Shift 键点按，press 按下，type 键入，pinch 捏合，pick 选取，choose 选取，select 选择。
- 句子使用全角标点（，。：；（）“”），破折号用“——”；中文与相邻的西文单词、数字之间加一个空格（如“已选择 3 个面”“导出 STEP”）。
- 命令、菜单、按钮名用简短的名词或动宾短语，不加句号；状态、提示、错误信息用完整句子。
- 保持不译：产品与公司名（OpenShape 3D、Claude、ChatGPT、Gemini、Blender、FreeCAD、SOLIDWORKS、Fusion、Onshape、SpaceMouse）、文件格式与标准（STEP、IGES、STL、3MF、OBJ、GLB、USDZ、DXF、SVG、PDF、MCP、API、ANSI、ISO、B-rep、IoU、RMS）、单位（mm、cm、in、°）、坐标轴字母（X、Y、Z）、按键符号（⌘、⇧、⌥）、token。
- “App” 按 Apple 用法保留为 “App”。

## 标准界面用语（Apple 简体中文）

| English | 中文 | 备注 |
|---|---|---|
| Cancel | 取消 | |
| Done / Finish | 完成 | |
| OK | 好 | |
| Close | 关闭 | |
| Save | 存储 | Apple 用“存储”，不用“保存” |
| Delete | 删除 | |
| Remove | 移除 | |
| Add | 添加 | |
| Create | 创建 | |
| New … | 新建… | 新建项目、新建文件夹 |
| Edit | 编辑 | |
| Undo / Redo | 撤销 / 重做 | |
| Cut / Copy / Paste | 剪切 / 拷贝 / 粘贴 | 拉伸切除的历史记录也用“剪切”（同 Fusion） |
| Duplicate | 复制 | |
| Select / Select All | 选择 / 全选 | |
| Rename | 重新命名 | |
| Share | 共享 | |
| Settings | 设置 | |
| Search | 搜索 | |
| Import / Export | 导入 / 导出 | |
| Open | 打开 | |
| Show / Hide | 显示 / 隐藏 | |
| Reset | 还原 | Reset to Default 还原为默认 |
| Apply | 应用 | |
| Replace | 替换 | |
| Send | 发送 | |
| Try Again | 再试一次 | |
| Clear | 清除 | |
| Choose… | 选取… | |
| Custom | 自定 | |
| Automatic / Auto | 自动 | |
| None | 无 | |
| On / Off | 打开 / 关闭 | 辅助功能值：开 / 关 |
| Name | 名称 | |
| Untitled | 未命名 | |
| Folder / Subfolder | 文件夹 / 子文件夹 | |
| Copy（副本后缀） | 副本 | |
| Version | 版本 | |
| Appearance / Theme | 外观 / 主题 | |
| Keyboard Shortcuts | 键盘快捷键 | Shortcut 快捷键 |
| Screenshot | 截屏 | |
| Files / Photos | 文件 / 照片 | 系统 App 名称 |
| Image | 图像 | |
| Account | 账户 | |
| Keychain | 钥匙串 | |
| Downloads | “下载”文件夹 | |

## App 结构

| English | 中文 | 备注 |
|---|---|---|
| Design | 设计 | 图库中的一个文档 |
| Designs Gallery | 设计图库 | Gallery 图库 |
| Project | 项目 | 命令名中的 Project（New Project 等） |
| Project（投影命令） | 投影 | App 中单独的 “Project” 键同时用作投影命令和命令类别名，统一译为“投影” |
| Items（面板） | 对象 | Items Sidebar 对象边栏 |
| History | 历史记录 | |
| Feature | 特征 | |
| Roll Back | 回退 | Rolled back 已回退 |
| Suppress / Unsuppress | 抑制 / 取消抑制 | |
| Variable | 变量 | |
| Expression | 表达式 | |
| Command Search | 命令搜索 | |
| Tool / Toolbar | 工具 / 工具栏 | Tool palette 工具面板 |
| Viewport | 视口 | |
| Gizmo | 操纵器 | |
| Pivot | 枢轴 | |
| Assistant / AI Assistant | 助手 / AI 助手 | |
| API key | API 密钥 | |
| Pairing Code | 配对码 | |
| Chat | 对话 | |
| Report a Bug | 报告错误 | Report 报告 |
| Sample Designs | 示例设计 | |
| Named version | 已命名的版本 | |
| Slicer | 切片软件 | |
| Units | 单位 | |

## 几何

| English | 中文 | 备注 |
|---|---|---|
| Body | 实体 | |
| Solid | 实体 | 与网格、片体对比时写“实心实体”；solid modeling 实体建模 |
| Mesh | 网格 | open mesh 开放网格；mesh-only 仅含网格 |
| Sheet（开放曲面体） | 片体 | |
| Surface | 曲面 | |
| Face | 面 | flat / planar face 平整面（区别于 Plane 平面）；round face 回转面（圆柱面或圆锥面）；curved face 曲面 |
| Edge | 边 | |
| Vertex | 顶点 | |
| Point | 点 | |
| Corner | 角点 | |
| Endpoint / Midpoint | 端点 / 中点 | |
| Center / Centre | 中心 | |
| Line | 直线 | |
| Curve | 曲线 | |
| Arc | 圆弧 | |
| Circle | 圆 | |
| Ellipse | 椭圆 | |
| Rectangle | 矩形 | |
| Polygon | 多边形 | Sides 边数 |
| Spline | 样条曲线 | Fit Point 拟合点；Control Point 控制点 |
| Helix | 螺旋线 | Pitch 螺距；Turns 圈数 |
| Text | 文本 | |
| Profile | 轮廓 | closed profile 封闭轮廓 |
| Outline | 轮廓线 | |
| Section（放样） | 截面 | |
| Plane | 平面 | Construction plane 构造平面；Ground plane 地平面；Midplane 中间平面 |
| Axis | 轴 | |
| Box / Cylinder / Sphere / Cone | 长方体 / 圆柱体 / 球体 / 圆锥 | |
| Radius / Diameter | 半径 / 直径 | |
| Angle | 角度 | |
| Distance | 距离 | |
| Length / Width / Height | 长度 / 宽度 / 高度 | |
| Thickness | 厚度 | |
| Area / Volume / Perimeter | 面积 / 体积 / 周长 | |
| Bounds | 包围盒 | |
| Geometry | 几何体 | 草图中：几何图元 |
| Sketch entity | 草图图元 | |
| Analytic B-rep | 解析 B-rep | analytic body 解析实体 |

## 草图与约束

| English | 中文 | 备注 |
|---|---|---|
| Sketch | 草图 | Sketching 绘制草图 |
| Constraint / Constrain | 约束 | |
| Auto-Constrain | 自动约束 | Inferences 推断 |
| Dimension | 尺寸 | |
| Construction（线） | 构造线 | Make Construction 转为构造线 |
| Construct（工具组） | 构造 | |
| Coincident | 重合 | |
| Collinear / Colinear | 共线 | |
| Concentric | 同心 | |
| Horizontal / Vertical | 水平 / 竖直 | |
| Parallel / Perpendicular | 平行 / 垂直 | |
| Tangent | 相切 | |
| Equal Length / Equal Radius | 等长 / 等半径 | |
| Symmetric | 对称 | |
| Lock / Unlock | 锁定 / 解锁 | |
| Fully defined | 完全定义 | |
| Trim | 修剪 | |
| Offset | 偏移 | |
| Mirror | 镜像 | |
| Snap / Snapping | 捕捉 | |
| Grid | 栅格 | 区别于 Mesh 网格 |
| Guide Lines / Guidepoints | 辅助线 / 辅助点 | |
| Symbol | 符号 | 可重复使用的草图图元组 |

## 建模命令

| English | 中文 | 备注 |
|---|---|---|
| Extrude | 拉伸 | |
| Revolve | 旋转 | 特征；与 Rotate 同词（同 Fusion、SOLIDWORKS） |
| Sweep | 扫掠 | |
| Loft | 放样 | |
| Fillet | 圆角 | |
| Chamfer | 倒角 | Setback 倒角距离 |
| Shell | 抽壳 | |
| Draft | 拔模 | |
| Push/Pull | 推拉 | |
| Offset Face / Offset Edge | 偏移面 / 偏移边 | |
| Move Face / Rotate Face / Scale Face | 移动面 / 旋转面 / 缩放面 | |
| Delete Face / Replace Face | 删除面 / 替换面 | |
| Imprint Edge | 压印边 | |
| Project | 投影 | |
| Wrap - Emboss | 包覆 - 浮雕 | |
| Split / Split Body | 分割 / 分割实体 | |
| Boolean | 布尔运算 | |
| Combine | 组合 | 命令类别 |
| Union | 合并 | |
| Subtract | 减去 | |
| Intersect | 相交 | |
| New Body | 新建实体 | |
| Tool（布尔运算） | 工具实体 | target body 目标实体 |
| Pattern | 阵列 | Linear 线性；Circular 环形 |
| Move | 移动 | |
| Rotate | 旋转 | |
| Translate | 平移 | |
| Scale | 缩放 | |
| Align | 对齐 | |
| Transform | 变换 | |
| Measure | 测量 | Pin 固定；Unpin 取消固定 |
| Blind | 给定深度 | 拉伸终止条件 |
| Through All | 完全贯穿 | |
| Up To Next | 成形到下一面 | |
| Heal | 修复 | |
| Stitch | 缝合 | |
| Re-pick | 重新选取 | |

## 视图与显示

| English | 中文 | 备注 |
|---|---|---|
| View | 视图 | |
| Front / Back | 前 / 后 | 视图方向；“%@ view” 拼为“前视图”等 |
| Top / Bottom | 上 / 下 | |
| Left / Right | 左 / 右 | 也用于工具栏位置 |
| Isometric | 等轴测 | |
| Orthographic | 正交 | |
| Field of View | 视野 | |
| Orbit | 环绕 | |
| Pan | 平移 | |
| Zoom | 缩放 | Zoom to Fit 缩放以适合 |
| Section View | 剖视图 | Section plane 剖切平面 |
| Isolate | 隔离 | |
| Shaded | 着色 | |
| Wireframe | 线框 | |
| X-Ray | X 光 | |
| Hidden Edges | 隐藏边 | |
| Zebra Analysis | 斑马纹分析 | |
| Curvature Map | 曲率图 | |
| Surface Analysis | 曲面分析 | |
| Visualization / Visualize | 可视化 | |
| Material | 材质 | 标题栏中的 MATERIAL：材料 |
| Decal | 贴花 | |
| Texture Mapping | 纹理映射 | |
| Environment | 环境 | |
| Opacity | 不透明度 | |
| Roughness / Metallic | 粗糙度 / 金属度 | |
| Glow / Emissive | 发光 / 自发光 | |
| Depth of Field | 景深 | |
| Capture | 截取 | |
| AR Preview | AR 预览 | |
| Tessellation | 曲面细分 | |
| Anti-Aliasing | 抗锯齿 | |

## 工程图（GB 用语）

| English | 中文 | 备注 |
|---|---|---|
| Drawing | 工程图 | |
| Sheet | 图纸 | |
| Title Block | 标题栏 | |
| SCALE | 比例 | |
| SHEET | 图纸 | 值为“A3，第 1 张 共 2 张” |
| DATE | 日期 | |
| PROJECTION | 投影法 | |
| First angle / Third angle | 第一角画法 / 第三角画法 | |
| COMPANY / Company | 单位名称 | |
| PART NO. / Part Number | 图样代号 | |
| REV / Revision | 版次 | |
| MATERIAL | 材料 | |
| DRAWN BY / Drawn By | 制图 | |
| CHECKED BY / Checked By | 审核 | |
| Section View / SECTION A-A | 剖视图 / 剖视图 A-A | |
| Detail View / DETAIL A | 局部放大图 / 局部放大图 A | |
| Standard | 标准 | |
| Note | 注释 | |
| Leader | 引线 | |
| Centreline | 中心线 | |
| Centre Marks | 中心标记 | |
| Bolt Circle | 螺栓分布圆 | |
| Hidden Lines | 隐藏线 | |
| Overall Dimensions | 外形尺寸 | |
| Tolerance | 公差 | |
| Symmetrical / Deviation / Limits / Basic | 对称 / 极限偏差 / 极限尺寸 / 理论正确尺寸 | 公差类型 |
| Upper / Lower | 上偏差 / 下偏差 | |
| Precision | 精度 | |
| Prefix / Suffix | 前缀 / 后缀 | |

## 精度报告

| English | 中文 | 备注 |
|---|---|---|
| Accuracy Report | 精度报告 | |
| Reference | 参考对象 | |
| Model | 模型 | |
| Deviation | 偏差 | Deviation Preview 偏差预览 |
| Silhouette overlap (IoU) | 剪影重叠率（IoU） | |
| Bias | 系统偏差 | |
| Scan | 扫描 | |

## 单位与材质名

| English | 中文 |
|---|---|
| Millimetres / Centimetres / Metres | 毫米 / 厘米 / 米 |
| Inches / Feet | 英寸 / 英尺 |
| Metal / Plastic / Rubber / Wood / Glass | 金属 / 塑料 / 橡胶 / 木材 / 玻璃 |
| Stone / Ceramic / Fabric / Paint | 石材 / 陶瓷 / 织物 / 漆面 |
| Steel / Stainless Steel / Cast Iron | 钢 / 不锈钢 / 铸铁 |
| Aluminum / Brass / Copper / Gold / Titanium / Chrome | 铝 / 黄铜 / 铜 / 金 / 钛 / 铬 |
| Brushed / Knurl / Wood Grain / Carbon Fibre / Speckle | 拉丝 / 滚花 / 木纹 / 碳纤维 / 斑点 |
| Gloss / Matte | 亮面 / 哑光 |
