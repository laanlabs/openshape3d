# OpenShape 3D — 한국어(ko) 용어집

기준: Autodesk Fusion · SOLIDWORKS · Onshape · Shapr3D · FreeCAD 한국어판의 CAD 용어, Apple 한국어 iOS/macOS의 표준 인터페이스 용어, 도면 표제란은 KS 제도 관행.

문체: 명령·메뉴·버튼은 짧은 명사형(돌출, 모깎기, 삭제). 상태 표시줄·힌트·오류는 합니다/하세요체. 개수는 "바디 3개"처럼 명사 + 수 + 단위. 삽입 값 뒤 조사는 `%@을(를)`, `%@이(가)`, `%@(으)로` 병기형.

번역하지 않는 것: OpenShape 3D, Claude, Claude Desktop, ChatGPT, Gemini, Anthropic, OpenAI, Google, Blender, FreeCAD, SOLIDWORKS, Fusion, Onshape, SpaceMouse, STEP, IGES, STL, 3MF, OBJ, GLB, USDZ, DXF, SVG, PDF, MCP, API, ANSI, ISO, B-rep, IoU, RMS, mm, cm, in, °, X/Y/Z, ⌘ ⇧ ⌥.

## 1. 모델링 도구와 명령

| English | 한국어 | 비고 |
|---|---|---|
| Sketch | 스케치 | |
| Extrude | 돌출 | |
| Revolve | 회전 | Fusion·Onshape 관행. Rotate와 같은 낱말이므로 문장에서는 "회전축", "회전 각도"로 구분 |
| Sweep | 스윕 | |
| Loft | 로프트 | |
| Helix | 나선 | Pitch = 피치, Turns = 회전 수 |
| Fillet | 모깎기 | |
| Chamfer | 모따기 | Setback = 모따기 거리 |
| Shell | 쉘 | hollow = 속 비움 |
| Draft | 구배 | Draft Face = 면 구배 |
| Push/Pull | 밀기/당기기 | |
| Offset | 오프셋 | Offset Face = 면 오프셋, Offset Plane = 오프셋 평면 |
| Project (tool) | 투영 | 문서로서의 Project는 "프로젝트" |
| Imprint Edge | 모서리 임프린트 | |
| Wrap - Emboss | 랩 - 엠보싱 | |
| Split / Split Body | 분할 / 바디 분할 | |
| Delete Face | 면 삭제 | |
| Replace Face | 면 대치 | Replace = 대치 (Apple) |
| Move Face / Rotate Face / Scale Face | 면 이동 / 면 회전 / 면 축척 | |
| Boolean | 부울 | |
| Combine | 결합 | 부울 도구 그룹 이름 |
| Union | 합집합 | 소문자 조각 union도 "합집합" |
| Subtract | 빼기 | 소문자 조각 subtract도 "빼기" |
| Intersect | 교차 | 소문자 조각 intersect도 "교차" |
| New Body | 새 바디 | |
| Cut | 잘라내기 | 편집 명령과 돌출 빼기 결과 공용 |
| Trim | 자르기 | 스케치 |
| Mirror | 미러 | Symmetric(대칭)과 구분 |
| Pattern | 패턴 | Linear = 선형, Circular = 원형, Count = 개수, Spacing = 간격 |
| Move | 이동 | Translate = 평행 이동 |
| Rotate | 회전 | Move / Rotate = 이동/회전 |
| Scale | 축척 | Uniform = 균등, Non-uniform = 비균등, Factor = 계수 |
| Align | 정렬 | |
| Transform | 변환 | |
| Modify | 수정 | |
| Construct | 구성 | Construction plane = 구성 평면 |
| Make Construction / Make Regular | 구성선으로 변경 / 일반 선으로 변경 | |
| Measure | 측정 | Pin = 고정, Unpin = 고정 해제 |
| Insert | 삽입 | |
| Symbol | 심볼 | |
| Decal | 데칼 | |
| Isolate | 격리 | |
| Suppress / Unsuppress | 억제 / 억제 해제 | |
| Roll Back | 롤백 | |
| End (extrude end condition) | 끝 조건 | Blind = 블라인드, Through All = 관통, Up To Next = 다음까지 |
| Symmetric (extrude) / Total | 대칭 / 전체 | |

## 2. 형상과 기하

| English | 한국어 | 비고 |
|---|---|---|
| Body | 바디 | |
| Solid | 솔리드 | |
| Mesh | 메시 | open mesh = 열린 메시 |
| Sheet (surface body) | 시트 바디 | 도면의 Sheet는 "시트" |
| Surface | 곡면 / 표면 | 형상 종류 = 곡면, 닿는 겉면 = 표면 |
| Face | 면 | flat face = 평평한 면, planar face = 평면, round face = 둥근 면, curved face = 곡면 |
| Edge | 모서리 | 스케치 직사각형의 edge는 "변" |
| Vertex / Corner | 꼭짓점 | |
| Point | 점 | Endpoint = 끝점, Midpoint = 중간점 |
| Center | 중심 | |
| Geometry | 형상 | |
| Shape | 형상 | |
| Part | 파트 | |
| Feature | 피처 | |
| Profile | 프로파일 | closed profile = 닫힌 프로파일 |
| Outline | 윤곽선 | |
| Region | 영역 | |
| Section (loft) | 단면 | |
| Path / Segment | 경로 / 세그먼트 | |
| Plane | 평면 | Midplane = 중간 평면, Ground plane = 바닥 평면 |
| Axis | 축 | revolve axis = 회전축, axis of symmetry = 대칭축 |
| Line | 선 | |
| Arc | 호 | |
| Circle | 원 | |
| Ellipse | 타원 | |
| Rectangle | 직사각형 | Diagonal = 대각선, Three-Point = 3점 |
| Polygon | 다각형 | Sides = 변 수 |
| Spline | 스플라인 | Fit Point = 맞춤점, Control Point = 제어점 |
| Text | 텍스트 | |
| Box / Cylinder / Sphere / Cone | 상자 / 원통 / 구 / 원뿔 | |
| Radius / Diameter | 반지름 / 지름 | |
| Length / Distance | 길이 / 거리 | |
| Width / Height / Depth | 폭 / 높이 / 깊이 | |
| Thickness | 두께 | |
| Angle | 각도 | |
| Area / Perimeter / Volume | 면적 / 둘레 / 부피 | |
| Bounds | 경계 | |
| Tessellation | 테셀레이션 | |
| Heal | 복구 (가져오기) / 메우기 (면 삭제) | |
| Stitch | 봉합 | |

## 3. 스케치 구속조건과 치수

| English | 한국어 | 비고 |
|---|---|---|
| Constraint | 구속조건 | Constrain = 구속, Auto-Constrain = 자동 구속 |
| Dimension | 치수 | |
| Coincident | 일치 | |
| Collinear / Colinear | 동일선상 | |
| Concentric | 동심 | |
| Horizontal / Vertical | 수평 / 수직 | |
| Parallel | 평행 | |
| Perpendicular | 직각 | Vertical(수직)과 구분 |
| Tangent | 접선 | |
| Equal Length / Equal Radius | 동일 길이 / 동일 반지름 | |
| Symmetric | 대칭 | |
| Lock / Unlock | 잠금 / 잠금 해제 | |
| Fully defined | 완전 정의 | |
| Sketch entity | 스케치 요소 | |
| Sketch geometry | 스케치 형상 | |
| Annotation | 주석 | |
| Variable | 변수 | |
| Expression | 수식 | |
| Snap / Snapping | 스냅 | Guide line = 안내선, Guidepoint = 안내점 |
| Grid | 그리드 | |
| Inferences | 추론 | |
| Tolerance | 공차 | |

## 4. 도면 (KS 제도 용어)

| English | 한국어 | 비고 |
|---|---|---|
| Drawing | 도면 | |
| Sheet | 시트 | |
| Title Block | 표제란 | |
| SCALE (title block) | 척도 | 설정 항목 Scale은 "축척" |
| PROJECTION | 투상법 | First angle = 제1각법, Third angle = 제3각법 |
| DATE | 날짜 | |
| COMPANY / Company | 회사명 / 회사 | |
| PART NO. / Part Number | 품번 | |
| REV / Revision | 개정 | |
| MATERIAL | 재질 | |
| DRAWN BY / Drawn By | 제도 / 제도자 | |
| CHECKED BY / Checked By | 검도 / 검도자 | |
| Standard | 규격 | |
| Section View / SECTION A-A | 단면도 / 단면 A-A | 3D 뷰포트의 Section View도 "단면도" |
| Detail View / DETAIL A | 상세도 / 상세도 A | |
| View (on a sheet) | 뷰 | |
| Front / Back / Top / Bottom / Right / Left | 정면 / 후면 / 윗면 / 아랫면 / 우측 / 좌측 | |
| Isometric | 등각 | |
| Orthographic | 직교 | |
| Hidden Lines | 숨은선 | |
| Centreline | 중심선 | Centre Marks = 중심 표시 |
| Bolt Circle | 볼트 원 | |
| Note | 노트 | |
| Leader | 지시선 | |
| Precision | 정밀도 | |
| Prefix / Suffix | 접두사 / 접미사 | |
| Symmetrical / Deviation / Limits / Basic (tolerance) | 대칭 / 편차 / 한계 / 기준 | Upper = 상한, Lower = 하한 |
| Magnify | 확대 배율 | |

## 5. 패널, 보기, 시각화

| English | 한국어 | 비고 |
|---|---|---|
| History | 히스토리 | |
| Items | 항목 | |
| Assistant / AI Assistant | 어시스턴트 / AI 어시스턴트 | |
| Pairing Code | 페어링 코드 | |
| Command Search | 명령 검색 | |
| Keyboard Shortcuts / Hotkeys | 키보드 단축키 / 단축키 | |
| Tool palette / Toolbar | 도구 팔레트 / 도구 막대 | |
| Gizmo | 기즈모 | |
| Viewport | 뷰포트 | |
| View (menu category) | 보기 | 명사로서의 view는 "뷰" |
| Display (mode) | 표시 | |
| Shaded / Wireframe / X-Ray | 음영 처리 / 와이어프레임 / X-Ray | |
| Zebra Analysis | 얼룩말 무늬 분석 | |
| Curvature Map | 곡률 맵 | |
| Surface Analysis | 곡면 분석 | |
| Orbit / Pan / Zoom | 궤도 회전 / 화면 이동 / 확대/축소 | |
| Zoom to Fit / Fit View | 창에 맞춤 / 뷰 맞춤 | |
| Field of View | 시야각 | |
| Depth of Field | 피사계 심도 | |
| Visualization / Visualize | 시각화 | |
| Material | 재질 | |
| Environment | 환경 | |
| Light | 조명 | |
| Opacity | 불투명도 | |
| Roughness / Metallic / Glow | 거칠기 / 금속성 / 발광 | |
| Accuracy Report | 정확도 보고서 | |
| Deviation Preview | 편차 미리보기 | |
| Reference | 참조 | |
| AR Preview | AR 미리보기 | |
| Slicer | 슬라이서 | |

## 6. 파일과 표준 인터페이스 용어 (Apple 한국어)

| English | 한국어 | 비고 |
|---|---|---|
| Design | 디자인 | |
| Project | 프로젝트 | |
| Gallery | 갤러리 | |
| Folder / Subfolder | 폴더 / 하위 폴더 | |
| Library | 라이브러리 | |
| Version | 버전 | |
| Import / Export | 가져오기 / 내보내기 | |
| Share | 공유 | |
| Save | 저장 | |
| Open | 열기 | |
| Close | 닫기 | |
| Cancel | 취소 | |
| Done | 완료 | |
| OK | 확인 | |
| Apply | 적용 | |
| Add | 추가 | |
| Create | 생성 | |
| Delete | 삭제 | |
| Remove | 제거 | |
| Rename | 이름 변경 | |
| Duplicate | 복제 | |
| Edit | 편집 | |
| Undo / Redo | 실행 취소 / 실행 복귀 | |
| Copy / Paste | 복사 / 붙여넣기 | |
| Select / Select All | 선택 / 전체 선택 | |
| Show / Hide | 표시 / 숨기기 | |
| Reset | 재설정 | |
| Settings | 설정 | |
| Default | 기본값 | |
| Custom | 사용자 설정 | |
| Preset | 프리셋 | |
| Untitled | 무제 | |
| Screenshot | 스크린샷 | |
| Report a Bug | 버그 신고 | bug report = 신고, accuracy report = 보고서 |
| Send | 보내기 | |
| Try Again | 다시 시도 | |
| Tap / Drag / Click | 탭 / 드래그 / 클릭 | |
| Device | 기기 | |
| Keychain | 키체인 | |
| Photos / Files | 사진 / 파일 | |
| On / Off | 켬 / 끔 | |
| None | 없음 | |
| Auto / Automatic | 자동 | |
