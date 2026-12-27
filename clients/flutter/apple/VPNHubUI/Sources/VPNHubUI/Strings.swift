// Written by i18n/i18n.py from i18n/strings.json: one text a line,
// zh-Hant, zh-Hans, yue and en, with tabs between.
let stringTable = #"""
VPN 已恢復	VPN 已恢复	VPN 已恢復	VPN is back
無法識別的鏈接，請使用面板上的 VPN-HUB 導入鏈接或訂閱鏈接	无法识别的链接，请使用面板上的 VPN-HUB 导入链接或订阅链接	認唔到呢條連結，請用面板上面嘅 VPN-HUB 導入連結或者訂閱連結	This link was not recognised. Use the VPN-HUB import link or the subscription link from the panel.
其他線路	其他线路	其他線路	Other lines
使用線路：{}	使用线路：{}	用緊線路：{}	Using line: {}
{} 連不上，暫時使用 {}	{} 连不上，暂时使用 {}	{} 連唔到，暫時用 {}	{} is unreachable, using {} for now
未能切換到所選線路，請再揀一次	未能切换到所选线路，请再选一次	轉唔到你揀嘅線路，請再揀一次	Could not switch to the line you chose. Please choose it again.
已取消多跳出口	已取消多跳出口	已取消多跳出口	Multi Hop exit turned off
多跳出口：{}	多跳出口：{}	多跳出口：{}	Multi Hop exit: {}
請先導入訂閱	请先导入订阅	請先導入訂閱	Import a subscription first
已暫停 VPN，{} 自動恢復	已暂停 VPN，{} 自动恢复	暫停咗 VPN，{} 自動恢復	VPN paused until {}
暫停未生效，已直接斷開	暂停未生效，已直接断开	暫停唔到，已經直接斷開	Pausing did not work, so the VPN was disconnected
暫停時間已到，恢復 VPN	暂停时间已到，恢复 VPN	暫停時間到，恢復 VPN	The pause is over, VPN resumed
偵測到 VPN-HUB 路由器「{}」	检测到 VPN-HUB 路由器“{}”	搵到 VPN-HUB 路由器「{}」	Found VPN-HUB router “{}”
已連上路由器「{}」的網絡，整個網絡已經翻牆，自動暫停本機 VPN	已连上路由器“{}”的网络，整个网络已经翻墙，自动暂停本机 VPN	連咗路由器「{}」嘅網絡，成個網絡已經翻牆，自動暫停呢部機嘅 VPN	You are on the network of router “{}”, which already uses the VPN, so this device's VPN is paused
已離開路由器的網絡，恢復 VPN	已离开路由器的网络，恢复 VPN	離開咗路由器嘅網絡，恢復 VPN	You left the router's network, VPN resumed
已和路由器「{}」配對	已和路由器“{}”配对	同路由器「{}」配對咗	Paired with router “{}”
這不是路由器配對二維碼	这不是路由器配对二维码	呢個唔係路由器配對二維碼	This is not a router pairing QR code
這個連結不完整，請在面板再產生一個	这个链接不完整，请在面板再产生一个	條連結唔完整，請喺面板再整一條	This link is incomplete. Create another one in the panel.
登入已逾時，請再輸入一次密碼	登录已超时，请再输入一次密码	登入逾時，請再入一次密碼	Sign-in timed out. Enter your password again.
已登入伺服器「{}」	已登录服务器“{}”	登入咗伺服器「{}」	Signed in to server “{}”
改用{}，重新連接	改用{}，重新连接	轉用{}，重新連接	Switching to {} and reconnecting
自動選擇	自动选择	自動揀	automatic selection
伺服器端口已更新，已重新載入設定	服务器端口已更新，已重新载入设置	伺服器端口更新咗，已經重新載入設定	The server's ports changed, settings reloaded
網絡已變更（{}），重新評估線路	网络已变更（{}），重新评估线路	網絡變咗（{}），重新評估線路	Network changed ({}), checking the lines again
流動數據	移动数据	流動數據	Mobile data
有線網絡	有线网络	有線網絡	Wired network
其他網絡	其他网络	其他網絡	Other network
本機網絡無法上網，暫停偵測	本机网络无法上网，暂停检测	呢部機上唔到網，暫停偵測	This device has no internet, checks paused
目前網絡限制 UDP，已改用 TCP 協議	目前网络限制 UDP，已改用 TCP 协议	而家嘅網絡限制 UDP，已經改用 TCP 協議	This network restricts UDP, switched to TCP protocols
所有節點都無法連接：伺服器 IP 可能被封鎖	所有节点都无法连接：服务器 IP 可能被封锁	所有節點都連唔到：伺服器 IP 可能被封	No node can be reached. The server's IP may be blocked.
智能選擇：{}	智能选择：{}	智能揀線：{}	Smart selection: {}
{} 已恢復，轉回所選線路	{} 已恢复，转回所选线路	{} 恢復咗，轉返去你揀嘅線路	{} is back, returned to the line you chose
多跳出口 {} 連不上，請換另一個國家或取消多跳	多跳出口 {} 连不上，请换另一个国家或取消多跳	多跳出口 {} 連唔到，請換第個國家或者取消多跳	The Multi Hop exit {} is unreachable. Choose another country or turn off Multi Hop.
多跳出口已恢復	多跳出口已恢复	多跳出口恢復咗	The Multi Hop exit is back
{} 端口 {} 疑似被封	{} 端口 {} 疑似被封	{} 端口 {} 懷疑被封	{} port {} may be blocked
{} 協議疑似被識別封鎖	{} 协议疑似被识别封锁	{} 協議懷疑被識別封鎖	The {} protocol may be detected and blocked
{}，伺服器已更換端口	{}，服务器已更换端口	{}，伺服器換咗端口	{}; the server has changed ports
{}，已通知伺服器	{}，已通知服务器	{}，通知咗伺服器	{}; the server has been told
{}（回報失敗：{}）	{}（上报失败：{}）	{}（回報唔到：{}）	{} (could not report it: {})
已向伺服器回報先前的連接中斷	已向服务器上报先前的连接中断	向伺服器回報咗之前嘅連接中斷	Reported the earlier outage to the server
未選擇	未选择	未揀	Not chosen
亞洲	亚洲	亞洲	Asia
北美洲	北美洲	北美洲	North America
歐洲	欧洲	歐洲	Europe
大洋洲	大洋洲	大洋洲	Oceania
中南美洲	中南美洲	中南美洲	Central and South America
非洲	非洲	非洲	Africa
其他	其他	其他	Other
找不到 sing-box 核心（應與程式放在同一目錄）	找不到 sing-box 核心（应与程序放在同一目录）	搵唔到 sing-box 核心（應該同程式放喺同一個目錄）	The sing-box core is missing (it should be in the app's own folder)
設定檔無效：{}	配置文件无效：{}	設定檔無效：{}	Invalid configuration: {}
sing-box 已退出 ({}){}{}	sing-box 已退出 ({}){}{}	sing-box 退出咗（{}）{}{}	sing-box quit ({}){}{}
\nTUN 模式需要以系統管理員身分執行本程式	\nTUN 模式需要以系统管理员身分运行本程序	\nTUN 模式要用系統管理員身分開呢個程式	\nTUN mode needs this app to run as administrator
未取得管理員權限：{}	未获取管理员权限：{}	攞唔到管理員權限：{}	Administrator rights were not granted: {}
核心啟動逾時	核心启动超时	核心啟動逾時	The core took too long to start
訂閱不存在或已停用（404）	订阅不存在或已停用（404）	訂閱唔存在或者已經停用（404）	This subscription does not exist or is disabled (404)
伺服器錯誤 {}: {}	服务器错误 {}: {}	伺服器錯誤 {}: {}	Server error {}: {}
無法連接訂閱伺服器：{}	无法连接订阅服务器：{}	連唔到訂閱伺服器：{}	Could not reach the subscription server: {}
已加入管理：{}	已加入管理：{}	加入咗管理：{}	Added to Manage: {}
加入失敗：{}	加入失败：{}	加入唔到：{}	Could not add it: {}
配對失敗：{}	配对失败：{}	配對唔到：{}	Pairing failed: {}
已導入：{}	已导入：{}	導入咗：{}	Imported: {}
導入失敗：{}	导入失败：{}	導入唔到：{}	Import failed: {}
連接	连接	連接	Connect
訂閱	订阅	訂閱	Subscriptions
管理	管理	管理	Manage
設定	设置	設定	Settings
找不到這個訂閱	找不到这个订阅	搵唔到呢個訂閱	This subscription was not found
找不到這部伺服器	找不到这台服务器	搵唔到呢部伺服器	This server was not found
找不到這部路由器	找不到这台路由器	搵唔到呢部路由器	This router was not found
不支援的操作	不支持的操作	唔支援呢個操作	This action is not supported
全局	全局	全局	Global
全部經 VPN	全部经 VPN	全部經 VPN	Everything through the VPN
分流	分流	分流	Split
國內網站直連，其他經 VPN	国内网站直连，其他经 VPN	國內網站直連，其他經 VPN	Chinese sites direct, the rest through the VPN
直連	直连	直連	Direct
不經 VPN	不经 VPN	唔經 VPN	Without the VPN
多跳	多跳	多跳	Multi Hop
經主機再到出口國家	经主机再到出口国家	經主機再去出口國家	Through the host, then the exit country
路由器的安全證書和配對時不同，可能重裝過系統，或者這不是你的路由器。請取消配對再重新配對。	路由器的安全证书和配对时不同，可能重装过系统，或者这不是你的路由器。请取消配对再重新配对。	路由器嘅安全證書同配對嗰陣唔同，可能重裝過系統，又或者呢部唔係你嘅路由器。請取消配對再重新配對。	The router's certificate is not the one it had when you paired. It may have been reinstalled, or this may not be your router. Unpair it and pair again.
密碼不正確	密码不正确	密碼唔啱	Wrong password
二維碼已過期或已使用，請在路由器重新產生	二维码已过期或已使用，请在路由器重新产生	二維碼過咗期或者用過，請喺路由器再整一個	This QR code has expired or was used already. Create a new one on the router.
這部裝置尚未配對，或已被路由器取消配對	这台设备尚未配对，或已被路由器取消配对	呢部裝置未配對，或者已經俾路由器取消配對	This device is not paired, or the router has unpaired it
嘗試次數過多，請 10 分鐘後再試	尝试次数过多，请 10 分钟后再试	試得太多次，請 10 分鐘後再試	Too many attempts. Try again in 10 minutes.
路由器的 VPN-HUB 版本太舊，請先更新	路由器的 VPN-HUB 版本太旧，请先更新	路由器嘅 VPN-HUB 版本太舊，請先更新	The router's VPN-HUB is too old. Update it first.
裝置地址無效	设备地址无效	裝置地址無效	Invalid device address
路由器回應 {}	路由器回应 {}	路由器回應 {}	The router answered {}
找不到這個備份	找不到这个备份	搵唔到呢個備份	This backup was not found
請輸入面板網址	请输入面板网址	請輸入面板網址	Enter the panel's address
面板網址不正確，例如 https://203.0.113.10:8443/xxxx/	面板网址不正确，例如 https://203.0.113.10:8443/xxxx/	面板網址唔啱，例如 https://203.0.113.10:8443/xxxx/	This is not a panel address. Example: https://203.0.113.10:8443/xxxx/
等候通行密鑰逾時，請再登入一次	等候通行密钥超时，请再登录一次	等通行密鑰等到逾時，請再登入一次	Waiting for the passkey timed out. Sign in again.
請用通行密鑰確認身份	请用通行密钥确认身份	請用通行密鑰確認身份	Confirm it's you with your passkey
伺服器沒有回應登入資料，請確認這是 VPN-HUB 面板網址	服务器没有回应登录信息，请确认这是 VPN-HUB 面板网址	伺服器冇回應登入資料，請確認呢個係 VPN-HUB 面板網址	The server sent no sign-in details. Check that this is the address of a VPN-HUB panel.
請先登入	请先登录	請先登入	Sign in first
登入已過期或管理員密碼已更改，請再輸入密碼	登录已过期或管理员密码已更改，请再输入密码	登入過咗期或者管理員密碼改咗，請再輸入密碼	Your sign-in has expired or the admin password was changed. Enter the password again.
連結已失效，請在面板再產生一個	链接已失效，请在面板再产生一个	條連結失效咗，請喺面板再整一條	This link no longer works. Create another one in the panel.
找不到面板：請貼上完整的面板網址（包括最後那段隨機路徑）	找不到面板：请粘贴完整的面板网址（包括最后那段随机路径）	搵唔到面板：請貼上完整嘅面板網址（包括最後嗰段隨機路徑）	Panel not found. Paste its full address, with the random path at the end.
伺服器錯誤 {}	服务器错误 {}	伺服器錯誤 {}	Server error {}
這不是 VPN-HUB 面板的回應，請確認網址	这不是 VPN-HUB 面板的回应，请确认网址	呢個唔係 VPN-HUB 面板嘅回應，請確認網址	This is not a VPN-HUB panel. Check the address.
這部伺服器使用自簽憑證。確認指紋與安裝時顯示的相同才信任。	这台服务器使用自签证书。确认指纹与安装时显示的相同才信任。	呢部伺服器用自簽證書。確認指紋同安裝嗰陣顯示嘅一樣先好信任。	This server uses a self-signed certificate. Trust it only if the fingerprint is the one shown when it was installed.
無法連接伺服器：{}	无法连接服务器：{}	連唔到伺服器：{}	Could not reach the server: {}
連線逾時	连线超时	連線逾時	The connection timed out
連線被拒絕（端口或防火牆）	连线被拒绝（端口或防火墙）	連線被拒絕（端口或者防火牆）	The connection was refused (port or firewall)
找不到這個網址	找不到这个网址	搵唔到呢個網址	This address was not found
用戶名或密碼錯誤	用户名或密码错误	用戶名或者密碼唔啱	Wrong username or password
嘗試次數太多，請稍後再試	尝试次数太多，请稍后再试	試得太多次，請遲啲再試	Too many attempts. Try again later.
新密碼最少 8 個字元	新密码至少 8 个字符	新密碼最少 8 個字元	The new password needs at least 8 characters
目前的密碼錯誤	目前的密码错误	而家嘅密碼唔啱	The current password is wrong
請輸入名稱	请输入名称	請輸入名稱	Enter a name
這個安裝方式不能在面板更新	这个安装方式不能在面板更新	呢個安裝方式唔可以喺面板更新	This kind of installation cannot be updated from the panel
連結已失效或已用過，請在面板再產生一個	链接已失效或已用过，请在面板再产生一个	條連結失效或者用過，請喺面板再整一條	This link has expired or was used already. Create another one in the panel.
請先新增通行密鑰	请先新增通行密钥	請先加通行密鑰	Add a passkey first
找不到這個通行密鑰	找不到这个通行密钥	搵唔到呢個通行密鑰	This passkey was not found
需要網域	需要域名	要有網域	A domain is needed
需要網域和有效憑證	需要域名和有效证书	要有網域同有效證書	A domain and a valid certificate are needed
已有同名用戶	已有同名用户	已經有同名嘅用戶	There is already a user with this name
最近動態	最近动态	最近動態	Recent activity
出口 {}	出口 {}	出口 {}	Exit {}
經{}連線	经{}连线	經{}連線	Connected with {}
你在{}	你在{}	你喺{}	You are in {}
重新偵測線路	重新检测线路	重新偵測線路	Check the lines again
還沒有訂閱	还没有订阅	仲未有訂閱	No subscriptions yet
在「訂閱」頁掃描管理員給你的二維碼，\n或貼上 vpnhub:// 鏈接。	在“订阅”页扫描管理员给你的二维码，\n或粘贴 vpnhub:// 链接。	喺「訂閱」頁掃描管理員俾你嘅二維碼，\n或者貼上 vpnhub:// 連結。	On the Subscriptions page, scan the QR code from your admin\nor paste a vpnhub:// link.
已受保護	已受保护	已受保護	Protected
由路由器保護	由路由器保护	由路由器保護	Protected by the router
已暫停	已暂停	暫停咗	Paused
連接中…	连接中…	連接緊…	Connecting…
斷開中…	断开中…	斷開緊…	Disconnecting…
連接失敗	连接失败	連唔到	Connection failed
未受保護	未受保护	未受保護	Not protected
網絡正常	网络正常	網絡正常	Network OK
UDP 受限	UDP 受限	UDP 受限	UDP restricted
伺服器無法連接	服务器无法连接	連唔到伺服器	Server unreachable
沒有網絡	没有网络	冇網絡	No network
偵測中	检测中	偵測緊	Checking
未連接	未连接	未連接	Not connected
智能選擇	智能选择	智能揀線	Smart
最低延遲	最低延迟	最低延遲	Lowest delay
手動選擇	手动选择	自己揀	Manual
線路：{}，{}	线路：{}，{}	線路：{}，{}	Line: {}, {}
線路	线路	線路	Line
網絡	网络	網絡	Network
「{}」已為整個網絡翻牆，離開後自動恢復	“{}”已为整个网络翻墙，离开后自动恢复	「{}」已經幫成個網絡翻牆，離開之後自動恢復	“{}” covers the whole network with the VPN. This device's VPN resumes when you leave.
路由器	路由器	路由器	Router
{} 自動恢復	{} 自动恢复	{} 自動恢復	Resumes at {}
正在建立加密通道	正在建立加密通道	整緊加密通道	Setting up the encrypted tunnel
正在關閉加密通道	正在关闭加密通道	閂緊加密通道	Closing the encrypted tunnel
請重試，或換一條線路	请重试，或换一条线路	請再試，或者換條線路	Try again, or choose another line
你的網絡流量沒有受到保護	你的网络流量没有受到保护	你嘅網絡流量冇受到保護	Your traffic is not protected
暫停 15 分鐘	暂停 15 分钟	暫停 15 分鐘	Pause 15 minutes
暫停 30 分鐘	暂停 30 分钟	暫停 30 分鐘	Pause 30 minutes
暫停 2 小時	暂停 2 小时	暫停 2 個鐘	Pause 2 hours
斷開	断开	斷開	Disconnect
暫停	暂停	暫停	Pause
立即恢復	立即恢复	即刻恢復	Resume now
重試	重试	再試	Try again
主機	主机	主機	Host
{} · 共 {} 部主機	{} · 共 {} 台主机	{} · 一共 {} 部主機	{} · {} hosts
已連接	已连接	連接咗	Connected
國家	国家	國家	Country
不經其他國家	不经其他国家	唔經其他國家	No other country
經主機再連去其他國家，按此選擇	经主机再连去其他国家，点此选择	經主機再去第個國家，撳呢度揀	Go on to another country through the host. Tap to choose.
出口未能連線	出口未能连线	出口連唔到	The exit is unreachable
這部裝置已關閉多跳	这台设备已关闭多跳	呢部裝置閂咗多跳	Multi Hop is off on this device
 · 負載 {}%	 · 负载 {}%	 · 負載 {}%	 · {}% load
選擇主機	选择主机	揀主機	Choose a host
換主機後會自動重新連接。	换主机后会自动重新连接。	換主機之後會自動重新連接。	The app reconnects by itself after a change.
在「訂閱」頁可以加入更多主機。	在“订阅”页可以加入更多主机。	喺「訂閱」頁可以加多啲主機。	Add more hosts on the Subscriptions page.
{} · {} 條線路	{} · {} 条线路	{} · {} 條線路	{} · {} lines
選擇線路	选择线路	揀線路	Choose a line
連接後可以手動選擇線路。	连接后可以手动选择线路。	連接之後可以自己揀線路。	You can choose a line once connected.
智能	智能	智能	Smart
手動	手动	手動	Manual
手動模式：所選線路連不上時才暫時用其他線路。WireGuard 和 OpenVPN 選用了才會啟動和測試。	手动模式：所选线路连不上时才暂时用其他线路。WireGuard 和 OpenVPN 选用了才会启动和测试。	手動模式：揀咗嗰條連唔到先暫時用其他線路。WireGuard 同 OpenVPN 揀咗先會啟動同測試。	Manual: another line is used only while yours does not answer. WireGuard and OpenVPN start, and are tested, only once picked.
找到新路由器	找到新路由器	搵到新路由器	New router found
VPN-HUB 路由器「{}」	VPN-HUB 路由器“{}”	VPN-HUB 路由器「{}」	VPN-HUB router “{}”
已配對	已配对	配對咗	Paired
配對後可在 App 控制路由器	配对后可在 App 控制路由器	配對之後可以喺 App 控制路由器	Pair it to control it from the app
開始設定	开始设置	開始設定	Set up
配對	配对	配對	Pair
正常	正常	正常	Normal
這個網絡限制 UDP，已改用 TCP 協議（VLESS、Shadowsocks、VMess）。	这个网络限制 UDP，已改用 TCP 协议（VLESS、Shadowsocks、VMess）。	呢個網絡限制 UDP，已經改用 TCP 協議（VLESS、Shadowsocks、VMess）。	This network restricts UDP, so TCP protocols are in use (VLESS, Shadowsocks, VMess).
本機可以上網，但所有線路都失敗：伺服器 IP 可能被封鎖。恢復連接後會自動通知管理員。	本机可以上网，但所有线路都失败：服务器 IP 可能被封锁。恢复连接后会自动通知管理员。	呢部機上到網，但係所有線路都失敗：伺服器 IP 可能被封。恢復連接之後會自動通知管理員。	This device is online but every line fails: the server's IP may be blocked. Your admin is told once the connection is back.
本機沒有網絡	本机没有网络	呢部機冇網絡	This device has no network
請檢查 Wi-Fi 或流動數據。	请检查 Wi-Fi 或移动数据。	請檢查 Wi-Fi 或者流動數據。	Check Wi-Fi or mobile data.
偵測中…	检测中…	偵測緊…	Checking…
未偵測	未检测	未偵測	Not checked
尚未偵測。	尚未检测。	仲未偵測。	Not checked yet.
剛剛偵測過。	刚刚检测过。	啱啱偵測過。	Checked just now.
{} 分鐘前偵測。	{} 分钟前检测。	{} 分鐘前偵測。	Checked {} min ago.
由最難被識別的線路開始用，連不上才逐條試其他線路。{}	从最难被识别的线路开始用，连不上才逐条试其他线路。{}	由最難俾人認出嘅線路開始用，連唔到先逐條試其他線路。{}	Starts on the line that is hardest to spot, and tries the others one by one only when it stops answering. {}
連接時和轉換網絡時測試所有線路，使用延遲最低的一條。	连接时和切换网络时测试所有线路，使用延迟最低的一条。	連接同轉網絡嗰陣測試晒所有線路，用延遲最低嗰條。	Tests every line on connecting and when the network changes, then uses the one with the lowest delay.
使用你在線路列表點選的線路。	使用你在线路列表点选的线路。	用你喺線路列表揀嘅線路。	Uses the line you tapped in the list.
逾時	超时	逾時	Timed out
最佳	最佳	最佳	Best
疑似被封	疑似被封	懷疑被封	May be blocked
易被識別	易被识别	易被識別	Easy to detect
請輸入網域，例如 netflix.com	请输入域名，例如 netflix.com	請輸入網域，例如 netflix.com	Enter a domain, such as netflix.com
管理員未為這個訂閱開啟多跳。	管理员未为这个订阅开启多跳。	管理員未幫呢個訂閱開多跳。	Your admin has not turned on Multi Hop for this subscription.
先連到「{}」，再經它去另一個國家的伺服器。網站看到的是出口的國家。	先连到“{}”，再经它去另一个国家的服务器。网站看到的是出口的国家。	先連去「{}」，再經佢去第個國家嘅伺服器。網站見到嘅係出口嘅國家。	Connects to “{}” first, then through it to a server in another country. Websites see the exit's country.
選擇出口	选择出口	揀出口	Choose an exit
NordVPN、Surfshark 或管理員提供的伺服器	NordVPN、Surfshark 或管理员提供的服务器	NordVPN、Surfshark 或者管理員提供嘅伺服器	Servers of NordVPN, Surfshark or your admin
未能連線：{}	未能连线：{}	連唔到：{}	Unreachable: {}
準備中	准备中	準備緊	Getting ready
，經 {}	，经 {}	，經 {}	, through {}
這部裝置	这台设备	呢部裝置	This device
全部經出口	全部经出口	全部經出口	Everything through the exit
經 VPN 的流量都去出口國家	经 VPN 的流量都去出口国家	經 VPN 嘅流量都去出口國家	All VPN traffic goes to the exit country
只限以下網域	只限以下域名	淨係以下網域	Only these domains
例如只讓串流網站去出口國家	例如只让串流网站去出口国家	例如淨係俾串流網站去出口國家	For example, only streaming sites use the exit country
以下網域以外	以下域名以外	以下網域以外	All but these domains
例如銀行網站留在主機所在地	例如银行网站留在主机所在地	例如銀行網站留喺主機所在地	For example, keep bank sites at the host's location
不使用多跳	不使用多跳	唔用多跳	No Multi Hop
這部裝置只經主機，其他裝置照用自己的設定	这台设备只经主机，其他设备照用自己的设置	呢部裝置淨係經主機，其他裝置照用自己嘅設定	This device stops at the host. Other devices keep their own settings.
經出口的網域	经出口的域名	經出口嘅網域	Domains through the exit
不經出口的網域	不经出口的域名	唔經出口嘅網域	Domains not through the exit
包括所有子網域	包括所有子域名	包埋所有子網域	Includes every subdomain
移除	移除	移除	Remove
例如 netflix.com	例如 netflix.com	例如 netflix.com	For example netflix.com
加入	加入	加入	Add
未加入網域：暫時沒有流量經出口。	未加入域名：暂时没有流量经出口。	未加網域：暫時冇流量經出口。	No domains yet, so nothing uses the exit.
多跳會較慢，因為多經一部伺服器。路由器的裝置可以在「路由器 → 裝置」逐部設定。	多跳会较慢，因为多经一台服务器。路由器的设备可以在“路由器 → 设备”逐台设置。	多跳會慢啲，因為多經一部伺服器。路由器嘅裝置可以喺「路由器 → 裝置」逐部設定。	Multi Hop is slower, as traffic passes one more server. Devices of a router are set one by one in Router → Devices.
出口未能連線：{}	出口未能连线：{}	出口連唔到：{}	The exit is unreachable: {}
已取消多跳	已取消多跳	取消咗多跳	Multi Hop turned off
已改用 {}	已改用 {}	轉咗用 {}	Switched to {}
自訂出口	自订出口	自訂出口	Custom exits
推薦	推荐	推介	Recommended
選擇出口國家（{}）	选择出口国家（{}）	揀出口國家（{}）	Choose the exit country ({})
取消多跳	取消多跳	取消多跳	Turn off Multi Hop
搜尋國家或城市	搜索国家或城市	搵國家或者城市	Search countries and cities
沒有符合的出口	没有符合的出口	冇符合嘅出口	No exit matches
{} 個地點{}	{} 个地点{}	{} 個地點{}	{} locations{}
 · 最低負載 {}%	 · 最低负载 {}%	 · 最低負載 {}%	 · lowest load {}%
收起城市	收起城市	收埋城市	Hide cities
顯示城市	显示城市	顯示城市	Show cities
 · 準備中	 · 准备中	 · 準備緊	 · getting ready
返回	返回	返回	Back
關閉	关闭	關閉	Close
取消	取消	取消	Cancel
確定	确定	確定	OK
複製	复制	複製	Copy
剪下	剪下	剪下	Cut
貼上	粘贴	貼上	Paste
全選	全选	揀晒	Select all
選擇時間	选择时间	揀時間	Choose a time
輸入時間	输入时间	輸入時間	Enter a time
時	时	時	Hour
分	分	分	Minute
上午	上午	上午	AM
下午	下午	下午	PM
伺服器	服务器	伺服器	Servers
登入已過期，按這裏重新登入	登录已过期，点这里重新登录	登入過咗期，撳呢度重新登入	Your sign-in has expired. Tap to sign in again.
新增伺服器	新增服务器	加伺服器	Add a server
用管理面板的用戶名和密碼登入任何 VPN-HUB 伺服器（Linux、Docker、OpenWrt），在 App 查看狀態、管理用戶、換端口、更新和更改密碼。	用管理面板的用户名和密码登录任何 VPN-HUB 服务器（Linux、Docker、OpenWrt），在 App 查看状态、管理用户、换端口、更新和更改密码。	用管理面板嘅用戶名同密碼登入任何 VPN-HUB 伺服器（Linux、Docker、OpenWrt），喺 App 睇狀態、管理用戶、換端口、更新同改密碼。	Sign in to any VPN-HUB server (Linux, Docker, OpenWrt) with its panel's username and password to see its status, manage users, change ports, update it and change the password.
{} · 已配對	{} · 已配对	{} · 配對咗	{} · Paired
未有配對路由器	未有配对路由器	未有配對嘅路由器	No paired router
VPN-HUB 路由器要先和這部裝置配對，才可以在 App 查看線路、切換節點和設定每部裝置的上網方式。只需配對一次。	VPN-HUB 路由器要先和这台设备配对，才可以在 App 查看线路、切换节点和设置每台设备的上网方式。只需配对一次。	VPN-HUB 路由器要同呢部裝置配對咗，先可以喺 App 睇線路、轉節點同設定每部裝置嘅上網方式。淨係要配對一次。	Pair a VPN-HUB router with this device to see its lines, switch nodes and choose how each device goes online. Once is enough.
設定新路由器	设置新路由器	設定新路由器	Set up a new router
配對「{}」	配对“{}”	配對「{}」	Pair “{}”
已在這個網絡找到（{}），用路由器管理密碼配對	已在这个网络找到（{}），用路由器管理密码配对	喺呢個網絡搵到（{}），用路由器管理密碼配對	Found on this network ({}). Pair with the router's admin password.
連上 VPN-HUB 路由器的 Wi-Fi 後，這裡和連接頁會出現配對按鈕。	连上 VPN-HUB 路由器的 Wi-Fi 后，这里和连接页会出现配对按钮。	連咗 VPN-HUB 路由器嘅 Wi-Fi 之後，呢度同連接頁會出現配對按鈕。	Join the Wi-Fi of a VPN-HUB router and a Pair button appears here and on the Connect page.
信任這部伺服器的憑證？	信任这台服务器的证书？	信任呢部伺服器嘅證書？	Trust this server's certificate?
這部伺服器用自簽憑證。請確認以下指紋和安裝時顯示的「Panel cert … SHA-256」相同：\n\n{}	这台服务器用自签证书。请确认以下指纹和安装时显示的“Panel cert … SHA-256”相同：\n\n{}	呢部伺服器用自簽證書。請確認以下指紋同安裝嗰陣顯示嘅「Panel cert … SHA-256」一樣：\n\n{}	This server uses a self-signed certificate. Check that this fingerprint is the “Panel cert … SHA-256” shown when it was installed:\n\n{}
信任並登入	信任并登录	信任並登入	Trust and sign in
重新登入	重新登录	重新登入	Sign in again
面板網址	面板网址	面板網址	Panel address
用戶名	用户名	用戶名	Username
密碼	密码	密碼	Password
安裝伺服器時畫面顯示的「Admin panel」網址、用戶名和密碼。App 不會保存密碼，只保存 90 日有效的登入憑證。	安装服务器时画面显示的“Admin panel”网址、用户名和密码。App 不会保存密码，只保存 90 天有效的登录凭证。	裝伺服器嗰陣畫面顯示嘅「Admin panel」網址、用戶名同密碼。App 唔會儲存密碼，淨係儲存 90 日有效嘅登入憑證。	The “Admin panel” address, username and password shown when the server was installed. The app does not keep the password, only a sign-in that lasts 90 days.
登入	登录	登入	Sign in
剛剛	刚刚	啱啱	Just now
{} 分鐘前	{} 分钟前	{} 分鐘前	{} min ago
{} 小時前	{} 小时前	{} 個鐘前	{} h ago
{} 日前	{} 天前	{} 日前	{} days ago
已套用	已套用	套用咗	Applied
已為所有協議換上新端口	已为所有协议换上新端口	幫所有協議換咗新端口	Every protocol has new ports
已為 {} 換上新端口	已为 {} 换上新端口	幫 {} 換咗新端口	{} has new ports
現在更新伺服器？	现在更新服务器？	而家更新伺服器？	Update the server now?
服務會中斷幾秒，已連接的用戶會自動重連。	服务会中断几秒，已连接的用户会自动重连。	服務會斷幾秒，連緊嘅用戶會自動重連。	The service stops for a few seconds. Connected users reconnect by themselves.
立即更新	立即更新	即刻更新	Update now
正在更新，伺服器會自動重新啟動	正在更新，服务器会自动重启	更新緊，伺服器會自動重新啟動	Updating. The server restarts by itself.
已排程，將在維護時段安裝	已排程，将在维护时段安装	排咗程，會喺維護時段安裝	Scheduled for the maintenance hours
已取消排程	已取消排程	取消咗排程	Schedule cancelled
從這部裝置移除「{}」？	从这台设备移除“{}”？	喺呢部裝置移除「{}」？	Remove “{}” from this device?
只會刪除這部裝置的登入資料，不會改動伺服器。	只会删除这台设备的登录信息，不会改动服务器。	淨係會刪除呢部裝置嘅登入資料，唔會改到伺服器。	Only the sign-in on this device is deleted. The server is not changed.
登入已過期或管理員密碼已更改	登录已过期或管理员密码已更改	登入過咗期或者管理員密碼改咗	Your sign-in has expired or the admin password was changed
再試	再试	再試	Try again
從這部裝置移除	从这台设备移除	喺呢部裝置移除	Remove from this device
sing-box 沒有運行	sing-box 没有运行	sing-box 冇運行	sing-box is not running
代理服務已停止，用戶暫時無法連接。	代理服务已停止，用户暂时无法连接。	代理服務停咗，用戶暫時連唔到。	The proxy service has stopped. Users cannot connect.
防火牆規則套用失敗	防火墙规则套用失败	套用唔到防火牆規則	The firewall rules could not be applied
伺服器 IP 可能被封鎖	服务器 IP 可能被封锁	伺服器 IP 可能被封	The server's IP may be blocked
{} 位用戶回報完全無法連接。如持續發生，請更換伺服器 IP。	{} 位用户上报完全无法连接。如持续发生，请更换服务器 IP。	{} 位用戶回報完全連唔到。如果持續，請換伺服器 IP。	{} users report that nothing connects. If it goes on, change the server's IP.
{} 可能被識別	{} 可能被识别	{} 可能被識別	{} may be detected
{} 位用戶回報這個協議的所有端口都無法連接，已自動換端口。	{} 位用户上报这个协议的所有端口都无法连接，已自动换端口。	{} 位用戶回報呢個協議所有端口都連唔到，已經自動換端口。	{} users report that no port of this protocol works. Its ports were changed.
{} 有端口被封	{} 有端口被封	{} 有端口被封	Some {} ports are blocked
{} 位用戶回報，已換上新端口。	{} 位用户上报，已换上新端口。	{} 位用戶回報，已經換咗新端口。	Reported by {} users. New ports are in use.
運行中	运行中	運行緊	Running
代理服務已停止	代理服务已停止	代理服務停咗	The proxy service has stopped
{} 位用戶，{} 位在線	{} 位用户，{} 位在线	{} 位用戶，{} 位在線	{} users, {} online
{} 分鐘後換端口	{} 分钟后换端口	{} 分鐘後換端口	Ports change in {} min
提示	提示	提示	Notices
用戶	用户	用戶	Users
新增	新增	加	Add
還沒有用戶	还没有用户	仲未有用戶	No users yet
端口和協議	端口和协议	端口同協議	Ports and protocols
全部換端口	全部换端口	全部換端口	Change all ports
已停用	已停用	停用咗	Disabled
端口 {}	端口 {}	端口 {}	Port {}
立即換端口	立即换端口	即刻換端口	Change the port now
定時自動換端口	定时自动换端口	定時自動換端口	Change ports on a schedule
間隔 {}	间隔 {}	每隔 {}	Every {}
換端口間隔	换端口间隔	換端口間隔	Change ports every
1 小時	1 小时	1 個鐘	1 hour
3 小時	3 小时	3 個鐘	3 hours
6 小時	6 小时	6 個鐘	6 hours
12 小時	12 小时	12 個鐘	12 hours
1 日	1 天	1 日	1 day
2 日	2 天	2 日	2 days
收到封鎖回報時立即換	收到封锁上报时立即换	收到封鎖回報即刻換	Change at once when a block is reported
端口範圍	端口范围	端口範圍	Port range
{}–{}，每個協議同時開 {} 個	{}–{}，每个协议同时开 {} 个	{}–{}，每個協議同時開 {} 個	{}–{}, {} open for each protocol
封鎖回報	封锁上报	封鎖回報	Block reports
24 小時內 {} 次	24 小时内 {} 次	24 個鐘內 {} 次	{} in 24 hours
軟件更新	软件更新	軟件更新	Software update
讀取中…	读取中…	讀取緊…	Loading…
目前版本 {}	目前版本 {}	而家嘅版本 {}	Current version {}
取消排程	取消排程	取消排程	Cancel the schedule
在維護時段更新	在维护时段更新	喺維護時段更新	Update in the maintenance hours
檢查更新	检查更新	檢查更新	Check for updates
管理員	管理员	管理員	Admin
更改管理員密碼	更改管理员密码	改管理員密碼	Change the admin password
登入帳號：{}	登录账号：{}	登入帳號：{}	Signed in as {}
通行密鑰（二步驗證）	通行密钥（两步验证）	通行密鑰（二步驗證）	Passkey (two-step sign-in)
登入時在密碼之後用通行密鑰確認	登录时在密码之后用通行密钥确认	登入嗰陣喺密碼之後用通行密鑰確認	Confirm with a passkey after the password
已過期	已过期	過咗期	Expired
在線 · {} · ↓ {}/s	在线 · {} · ↓ {}/s	在線 · {} · ↓ {}/s	Online · {} · ↓ {}/s
共 {}{}	共 {}{}	一共 {}{}	{} in total{}
 · 最後連線 {}	 · 最后连线 {}	 · 最後連線 {}	 · last online {}
正在下載並安裝 {}…	正在下载并安装 {}…	下載同安裝緊 {}…	Downloading and installing {}…
已安裝 {}，正在重新啟動…	已安装 {}，正在重启…	裝咗 {}，重新啟動緊…	{} is installed, restarting…
按「檢查更新」查看新版本	点“检查更新”查看新版本	撳「檢查更新」睇新版本	Tap “Check for updates” to look for a new version
已是最新版本	已是最新版本	已經係最新版本	This is the latest version
{} {}可用	{} {}可用	{} {}可以更新	{}: {} available
修正版	修正版	修正版	fix
功能更新	功能更新	功能更新	new version
新增用戶	新增用户	加用戶	Add a user
名稱	名称	名稱	Name
例如 alice	例如 alice	例如 alice	For example alice
備註（可選）	备注（可选）	備註（可選）	Note (optional)
有效期	有效期	有效期	Valid for
不限	不限	不限	No limit
30 日	30 天	30 日	30 days
90 日	90 天	90 日	90 days
1 年	1 年	1 年	1 year
已新增用戶「{}」	已新增用户“{}”	加咗用戶「{}」	User “{}” added
起點	起点	起點	From
終點	终点	終點	To
每個協議同時開放的端口數	每个协议同时开放的端口数	每個協議同時開放嘅端口數	Open ports for each protocol
端口範圍要在伺服器防火牆和雲端安全組放行。	端口范围要在服务器防火墙和云端安全组放行。	端口範圍要喺伺服器防火牆同雲端安全組放行。	Allow this range in the server's firewall and the cloud provider's security group.
套用	套用	套用	Apply
端口範圍要在 1024–65535 之間，終點大過起點	端口范围要在 1024–65535 之间，终点大过起点	端口範圍要喺 1024–65535 之間，終點要大過起點	The range must be within 1024–65535 and end above its start
目前的密碼	目前的密码	而家嘅密碼	Current password
新密碼（最少 8 個字元）	新密码（至少 8 个字符）	新密碼（最少 8 個字元）	New password (at least 8 characters)
再輸入新密碼	再输入新密码	再入一次新密碼	New password again
網頁面板和其他已登入的裝置要用新密碼重新登入。	网页面板和其他已登录的设备要用新密码重新登录。	網頁面板同其他登入咗嘅裝置要用新密碼重新登入。	The web panel and other signed-in devices need the new password to sign in again.
更改	更改	改	Change
兩次輸入的新密碼不同	两次输入的新密码不同	兩次入嘅新密碼唔同	The two new passwords differ
已更改管理員密碼	已更改管理员密码	改咗管理員密碼	Admin password changed
已更改管理員密碼，請重新登入	已更改管理员密码，请重新登录	改咗管理員密碼，請重新登入	Admin password changed. Sign in again.
先在管理面板的「設定 → 多跳」連接 NordVPN、Surfshark 或上載 WireGuard 檔案，才可以為用戶開啟。	先在管理面板的“设置 → 多跳”连接 NordVPN、Surfshark 或上传 WireGuard 文件，才可以为用户开启。	先喺管理面板嘅「設定 → 多跳」連接 NordVPN、Surfshark 或者上載 WireGuard 檔案，先可以幫用戶開。	First connect NordVPN or Surfshark, or upload a WireGuard file, in the panel under Settings → Multi Hop. Then you can turn it on for users.
允許 {} 經另一個國家的出口上網（包括配對了這個訂閱的路由器）	允许 {} 经另一个国家的出口上网（包括配对了这个订阅的路由器）	容許 {} 經第個國家嘅出口上網（包括配對咗呢個訂閱嘅路由器）	Lets {} go online through an exit in another country (also a router that uses this subscription)
出口	出口	出口	Exit
未選擇（用戶可以在 App 自己揀）	未选择（用户可以在 App 自己选）	未揀（用戶可以喺 App 自己揀）	Not chosen (the user can choose in the app)
已更新	已更新	更新咗	Updated
用 VPN-HUB App 掃描即可導入	用 VPN-HUB App 扫描即可导入	用 VPN-HUB App 掃描就可以導入	Scan with the VPN-HUB app to import
已複製分享連結：用戶一按就會打開 App（未安裝會先去下載）	已复制分享链接：用户一点就会打开 App（未安装会先去下载）	複製咗分享連結：用戶一撳就會開 App（未裝會先去下載）	Share link copied. It opens the app, or the download page if the app is not installed.
複製分享連結	复制分享链接	複製分享連結	Copy the share link
已複製導入鏈接	已复制导入链接	複製咗導入連結	Import link copied
複製導入鏈接	复制导入链接	複製導入連結	Copy the import link
已複製訂閱鏈接	已复制订阅链接	複製咗訂閱連結	Subscription link copied
複製訂閱鏈接	复制订阅链接	複製訂閱連結	Copy the subscription link
請先在系統設定開啟 NFC	请先在系统设置开启 NFC	請先喺系統設定開 NFC	Turn on NFC in the system settings first
NFC 傳送	NFC 发送	NFC 傳送	Send by NFC
用戶在 App 按「NFC 獲取」，兩部手機背對背就收到	用户在 App 点“NFC 获取”，两部手机背对背就收到	用戶喺 App 撳「NFC 獲取」，兩部手機背對背就收到	The user taps “Get by NFC” in the app and holds the phones back to back
寫入 NFC 貼紙	写入 NFC 贴纸	寫入 NFC 貼紙	Write an NFC sticker
用戶的手機碰一碰貼紙就會導入	用户的手机碰一碰贴纸就会导入	用戶部手機掂一掂貼紙就會導入	A tap of the phone on the sticker imports it
已寫入 NFC 貼紙	已写入 NFC 贴纸	寫咗入 NFC 貼紙	NFC sticker written
狀態	状态	狀態	Status
連線	连线	連線	Connection
在線，{} 部裝置	在线，{} 台设备	在線，{} 部裝置	Online, {} devices
未曾連線	未曾连线	未連過	Never connected
最後 {}	最后 {}	最後 {}	Last {}
速度	速度	速度	Speed
用量	用量	用量	Usage
（已過期）	（已过期）	（過咗期）	 (expired)
啟用	启用	啟用	Enabled
更改有效期	更改有效期	改有效期	Change the expiry
由今日起 30 日	由今日起 30 天	由今日起 30 日	30 days from today
由今日起 90 日	由今日起 90 天	由今日起 90 日	90 days from today
由今日起 1 年	由今日起 1 年	由今日起 1 年	1 year from today
重設連結	重设链接	重設連結	Reset the link
舊的二維碼和訂閱鏈接立即失效	旧的二维码和订阅链接立即失效	舊嘅二維碼同訂閱連結即刻失效	The old QR code and links stop working at once
重設「{}」的連結？	重设“{}”的链接？	重設「{}」嘅連結？	Reset the link of “{}”?
要把新的二維碼發給這位用戶。	要把新的二维码发给这位用户。	要將新嘅二維碼傳俾呢位用戶。	Send this user the new QR code.
重設	重设	重設	Reset
已重設，請把新的二維碼發給用戶	已重设，请把新的二维码发给用户	重設咗，請將新嘅二維碼傳俾用戶	Reset. Send the user the new QR code.
刪除用戶	删除用户	刪除用戶	Delete the user
刪除「{}」？	删除“{}”？	刪除「{}」？	Delete “{}”?
這位用戶會立即斷線，不能復原。	这位用户会立即断线，不能恢复。	呢位用戶會即刻斷線，復原唔到。	This user is cut off at once. This cannot be undone.
刪除	删除	刪除	Delete
已刪除用戶	已删除用户	刪除咗用戶	User deleted
OpenWrt 路由器	OpenWrt 路由器	OpenWrt 路由器	OpenWrt router
暫時沒有封鎖紀錄。客戶端偵測到端口被封時，紀錄會顯示在這裏。	暂时没有封锁纪录。客户端检测到端口被封时，纪录会显示在这里。	暫時冇封鎖紀錄。App 偵測到端口被封，紀錄就會喺呢度出現。	No blocks recorded. When an app finds a blocked port, it is listed here.
完全無法連接伺服器	完全无法连接服务器	完全連唔到伺服器	The server cannot be reached at all
{} 所有端口無法連接	{} 所有端口无法连接	{} 所有端口都連唔到	No port of {} works
{} 端口 {} 被封	{} 端口 {} 被封	{} 端口 {} 被封	{} port {} is blocked
這部伺服器的版本未支援通行密鑰，請先更新伺服器	这台服务器的版本未支持通行密钥，请先更新服务器	呢部伺服器嘅版本未支援通行密鑰，請先更新伺服器	This server is too old for passkeys. Update it first.
無法打開瀏覽器	无法打开浏览器	開唔到瀏覽器	Could not open the browser
登入時需要通行密鑰？	登录时需要通行密钥？	登入要用通行密鑰？	Require a passkey to sign in?
其他已登入的瀏覽器和 App 會被登出，要用密碼加通行密鑰再登入。這部手機會保持登入。	其他已登录的浏览器和 App 会被退出登录，要用密码加通行密钥再登录。这部手机会保持登录。	其他登入咗嘅瀏覽器同 App 會登出，要用密碼加通行密鑰再登入。呢部手機會保持登入。	Other browsers and apps are signed out and need the password and a passkey. This phone stays signed in.
開啟	开启	開啟	On
關閉通行密鑰？	关闭通行密钥？	閂咗通行密鑰？	Turn off passkeys?
之後只用密碼就可以登入。	之后只用密码就可以登录。	之後淨係用密碼就可以登入。	The password alone will be enough to sign in.
已開啟通行密鑰	已开启通行密钥	開咗通行密鑰	Passkey sign-in is on
已關閉通行密鑰	已关闭通行密钥	閂咗通行密鑰	Passkey sign-in is off
之後不能再用它登入。	之后不能再用它登录。	之後唔可以再用佢登入。	It can no longer be used to sign in.
已刪除	已删除	刪除咗	Deleted
通行密鑰	通行密钥	通行密鑰	Passkeys
開啟後，在面板或 App 登入時，輸入密碼後要用通行密鑰確認（指紋、面容或螢幕鎖）。這部手機確認一次之後不用再登入。	开启后，在面板或 App 登录时，输入密码后要用通行密钥确认（指纹、面容或屏幕锁）。这部手机确认一次之后不用再登录。	開咗之後，喺面板或者 App 登入，入完密碼要用通行密鑰確認（指紋、面容或者螢幕鎖）。呢部手機確認一次之後唔使再登入。	When on, signing in to the panel or the app also needs a passkey (fingerprint, face or screen lock) after the password. This phone needs it only once.
登入時需要通行密鑰	登录时需要通行密钥	登入時需要通行密鑰	Require a passkey to sign in
這個網域沒有可用的通行密鑰，暫時只需要密碼	这个域名没有可用的通行密钥，暂时只需要密码	呢個網域冇可用嘅通行密鑰，暫時淨係要密碼	No passkey works on this domain, so the password alone is enough for now
已登記	已登记	已登記	Registered
為 {} 建立，現在的網域用不到	为 {} 建立，现在的域名用不了	為 {} 建立，而家嘅網域用唔到	Made for {}, not usable on the current domain
新增通行密鑰	新增通行密钥	加通行密鑰	Add a passkey
在瀏覽器建立，存在這部手機（或 Google 密碼管理工具）	在浏览器建立，存在这部手机（或 Google 密码管理工具）	喺瀏覽器建立，存喺呢部手機（或者 Google 密碼管理工具）	Made in the browser and kept on this phone (or in Google Password Manager)
把手機背面貼近管理員的手機	把手机背面贴近管理员的手机	將手機背面貼近管理員部手機	Hold the back of your phone to the admin's phone
管理員在 App 的用戶頁按「NFC 傳送」。也可以讀取 VPN-HUB 的 NFC 貼紙。	管理员在 App 的用户页点“NFC 发送”。也可以读取 VPN-HUB 的 NFC 贴纸。	管理員喺 App 嘅用戶頁撳「NFC 傳送」。亦可以讀取 VPN-HUB 嘅 NFC 貼紙。	The admin taps “Send by NFC” on your page in the app. A VPN-HUB NFC sticker works too.
正在用 NFC 傳送「{}」	正在用 NFC 发送“{}”	用緊 NFC 傳送「{}」	Sending “{}” by NFC
請用戶打開 VPN-HUB App，在「訂閱」按「NFC 獲取」，然後兩部手機背對背貼近。保持這個畫面亮著。	请用户打开 VPN-HUB App，在“订阅”点“NFC 获取”，然后两部手机背对背贴近。保持这个画面亮著。	請用戶打開 VPN-HUB App，喺「訂閱」撳「NFC 獲取」，然後兩部手機背對背貼近。保持呢個畫面着住。	Ask the user to open the VPN-HUB app, tap “Get by NFC” under Subscriptions, and hold the phones back to back. Keep this screen on.
已傳送	已发送	傳送咗	Sent
把 NFC 貼紙貼近手機背面	把 NFC 贴纸贴近手机背面	將 NFC 貼紙貼近手機背面	Hold the NFC sticker to the back of the phone
寫入後，用戶用手機碰一碰貼紙就會打開 App 導入（未安裝會先去下載）。	写入后，用户用手机碰一碰贴纸就会打开 App 导入（未安装会先去下载）。	寫完之後，用戶用手機掂一掂貼紙就會打開 App 導入（未裝會先去下載）。	Once written, a tap of the user's phone opens the app and imports it (or the download page if the app is not installed).
已寫入貼紙	已写入贴纸	寫咗入貼紙	Sticker written
用通行密鑰確認	用通行密钥确认	用通行密鑰確認	Confirm with a passkey
瀏覽器已打開面板的確認頁。按「使用通行密鑰」，用指紋、面容或螢幕鎖確認，然後回到這裏。	浏览器已打开面板的确认页。点“使用通行密钥”，用指纹、面容或屏幕锁确认，然后回到这里。	瀏覽器打開咗面板嘅確認頁。撳「使用通行密鑰」，用指紋、面容或者螢幕鎖確認，然後返嚟呢度。	The panel's confirmation page is open in the browser. Tap “Use a passkey”, confirm with your fingerprint, face or screen lock, then come back here.
再打開確認頁	再打开确认页	再打開確認頁	Open the page again
已導入：{}（{} 個節點）	已导入：{}（{} 个节点）	導入咗：{}（{} 個節點）	Imported: {} ({} nodes)
導入訂閱	导入订阅	導入訂閱	Import a subscription
vpnhub://import?... 或 https://.../s/...	vpnhub://import?... 或 https://.../s/...	vpnhub://import?... 或 https://.../s/...	vpnhub://import?... or https://.../s/...
導入	导入	導入	Import
從管理員取得二維碼或 vpnhub:// 鏈接。端口輪換後，訂閱會在連接期間自動更新。	从管理员获取二维码或 vpnhub:// 链接。端口轮换后，订阅会在连接期间自动更新。	向管理員攞二維碼或者 vpnhub:// 連結。換咗端口之後，訂閱會喺連接期間自動更新。	Get a QR code or a vpnhub:// link from your admin. When ports change, the subscription updates by itself while connected.
貼上鏈接	粘贴链接	貼上連結	Paste a link
掃描二維碼	扫描二维码	掃描二維碼	Scan a QR code
NFC 獲取	NFC 获取	NFC 獲取	Get by NFC
管理員在面板的「用戶 → 鏈接與二維碼」可以找到你的 VPN-HUB 二維碼。	管理员在面板的“用户 → 链接与二维码”可以找到你的 VPN-HUB 二维码。	管理員喺面板嘅「用戶 → 連結與二維碼」可以搵到你嘅 VPN-HUB 二維碼。	Your admin finds your VPN-HUB QR code in the panel, under Users → Links and QR code.
從未	从未	從來未	Never
{}　{} 條線路　更新於 {}{}	{}　{} 条线路　更新于 {}{}	{}　{} 條線路　更新時間 {}{}	{}　{} lines　Updated {}{}
\n伺服器證書已鎖定	\n服务器证书已锁定	\n伺服器證書鎖定咗	\nServer certificate pinned
更新失敗：{}	更新失败：{}	更新唔到：{}	Update failed: {}
更新	更新	更新	Update
自動取得 IP	自动获取 IP	自動攞 IP	Automatic (DHCP)
寬頻撥號（PPPoE）	宽带拨号（PPPoE）	寬頻撥號（PPPoE）	Broadband sign-in (PPPoE)
固定 IP	固定 IP	固定 IP	Static IP
沒有 WAN 插口	没有 WAN 插口	冇 WAN 插口	No WAN port
網線未插好	网线未插好	網線未插好	Cable not plugged in
用戶名或密碼不對	用户名或密码不对	用戶名或者密碼唔啱	Wrong username or password
正在撥號	正在拨号	撥緊號	Signing in
正在取得 IP	正在获取 IP	攞緊 IP	Getting an IP address
更改上網方式？	更改上网方式？	改上網方式？	Change the internet connection?
互聯網會中斷一陣子。Wi-Fi 不受影響，設定不對可以再改。	互联网会中断一会儿。Wi-Fi 不受影响，设置不对可以再改。	互聯網會斷一陣。Wi-Fi 唔受影響，設定唔啱可以再改。	The internet drops for a moment. Wi-Fi stays up, so you can change this again if it is wrong.
已更改，正在連接	已更改，正在连接	改咗，連接緊	Changed, connecting
寬頻	宽带	寬頻	Broadband
上網方式	上网方式	上網方式	Connection type
寬頻商提供的帳號	运营商提供的账号	寬頻商俾嘅帳號	The account from your broadband provider
不變	不变	唔變	Unchanged
寬頻商提供的地址	运营商提供的地址	寬頻商俾嘅地址	The addresses from your broadband provider
IP 地址	IP 地址	IP 地址	IP address
子網掩碼	子网掩码	子網掩碼	Subnet mask
閘道	网关	閘道	Gateway
自訂 DNS	自订 DNS	自己填 DNS	Custom DNS
寬頻商沒有要求就不用填。	运营商没有要求就不用填。	寬頻商冇要求就唔使填。	Leave these alone unless your provider asks for them.
沒有	没有	冇	None
自動	自动	自動	Automatic
MAC 地址	MAC 地址	MAC 地址	MAC address
預設	默认	預設	Default
儲存	保存	儲存	Save
跟裝置	跟设备	跟裝置	Follow device
經 VPN	经 VPN	經 VPN	Through the VPN
常用服務	常用服务	常用服務	Popular services
「跟裝置」即是按每部裝置的上網方式。	“跟设备”即是按每台设备的上网方式。	「跟裝置」即係跟返每部裝置嘅上網方式。	“Follow device” uses the mode of each device.
端口開放	端口开放	端口開放	Open ports
WAN 是內網地址（{}），外面連不進來。請把上層路由器改為橋接，或者向寬頻商申請公網 IP。	WAN 是内网地址（{}），外面连不进来。请把上层路由器改为桥接，或者向运营商申请公网 IP。	WAN 係內網地址（{}），出面連唔到入嚟。請將上層路由器改做橋接，或者向寬頻商申請公網 IP。	The WAN address is private ({}), so nothing outside can connect. Put the router above this one in bridge mode, or ask your provider for a public IP.
外面用 {} 加端口連接。	外面用 {} 加端口连接。	出面用 {} 加端口連接。	From outside, connect to {} with the port.
沒有開放端口	没有开放端口	冇開放端口	No open ports
已關閉	已关闭	閂咗	Off
請選擇裝置	请选择设备	請揀裝置	Choose a device
新增端口	新增端口	加端口	Add a port
端口	端口	端口	Port
通往	通往	通往	Goes to
一部裝置	一台设备	一部裝置	A device
路由器本身	路由器本身	路由器自己	The router itself
裝置	设备	裝置	Device
選擇	选择	揀	Choose
可以填範圍，例如 5000-5010。裝置會固定使用現在的 IP。	可以填范围，例如 5000-5010。设备会固定使用现在的 IP。	可以填範圍，例如 5000-5010。裝置會固定用而家嘅 IP。	A range works too, such as 5000-5010. The device keeps its current IP.
協議	协议	協議	Protocol
外部端口	外部端口	外部端口	Outside port
裝置端口	设备端口	裝置端口	Device port
相同	相同	一樣	Same
選填	选填	選填	Optional
自訂網址	自订网址	自訂網址	Custom address
服務商	服务商	服務商	Provider
更新網址	更新网址	更新網址	Update URL
網域	域名	網域	Domain
現在的 IP	现在的 IP	而家嘅 IP	Current IP
未知	未知	唔知	Unknown
上次更新	上次更新	上次更新	Last update
錯誤	错误	錯誤	Error
DDNS 已開啟	DDNS 已开启	開咗 DDNS	DDNS is on
已儲存	已保存	儲存咗	Saved
請貼上連結	请粘贴链接	請貼上連結	Paste the link
導入未完成，請稍後再看	导入未完成，请稍后再看	導入未完成，請遲啲再睇	The import is still going. Look again later.
這部裝置的訂閱	这台设备的订阅	呢部裝置嘅訂閱	Subscriptions on this device
連結	链接	連結	Link
路由器密碼	路由器密码	路由器密碼	Router password
現在的密碼	现在的密码	而家嘅密碼	Current password
最少 6 個字。登入路由器網頁和 SSH 也是用這個密碼。	至少 6 个字。登录路由器网页和 SSH 也是用这个密码。	最少 6 個字。登入路由器網頁同 SSH 都係用呢個密碼。	At least 6 characters. Also used for the router's web page and SSH.
新密碼	新密码	新密碼	New password
再輸入一次	再输入一次	再輸入一次	Enter it again
新密碼最少 6 個字	新密码至少 6 个字	新密碼最少 6 個字	The new password needs at least 6 characters
兩次輸入的密碼不同	两次输入的密码不同	兩次輸入嘅密碼唔同	The passwords differ
路由器密碼已更改	路由器密码已更改	改咗路由器密碼	Router password changed
請輸入路由器密碼	请输入路由器密码	請輸入路由器密碼	Enter the router's password
重設「{}」？	重设“{}”？	重設「{}」？	Reset “{}”?
所有設定會清除，不能復原。	所有设置会清除，不能恢复。	所有設定會清除，復原唔到。	Every setting is erased. This cannot be undone.
重設路由器	重设路由器	重設路由器	Reset the router
路由器正在重新啟動，約一分鐘。	路由器正在重启，约一分钟。	路由器重新啟動緊，大約一分鐘。	The router is restarting. About a minute.
之後連接這個 Wi-Fi，再打開 App 設定	之后连接这个 Wi-Fi，再打开 App 设置	之後連接呢個 Wi-Fi，再打開 App 設定	Then join this Wi-Fi and open the app to set it up
之後用網線連接 LAN 插口，再打開 App 設定	之后用网线连接 LAN 插口，再打开 App 设置	之後用網線連接 LAN 插口，再打開 App 設定	Then connect to a LAN port by cable and open the app to set it up
完成	完成	完成	Done
路由器會返回首次設定。Wi-Fi、寬頻帳號、端口、裝置規則、訂閱、密碼和所有配對都會清除，已安裝的套件會保留。	路由器会返回首次设置。Wi-Fi、宽带账号、端口、设备规则、订阅、密码和所有配对都会清除，已安装的软件包会保留。	路由器會返去首次設定。Wi-Fi、寬頻帳號、端口、裝置規則、訂閱、密碼同所有配對都會清除，裝咗嘅套件會保留。	The router goes back to first-time setup. Wi-Fi, broadband account, ports, device rules, subscription, password and every pairing are erased. Installed packages stay.
重設所有設定	重设所有设置	重設所有設定	Reset all settings
路由器離線	路由器离线	路由器離線	Router offline
寬頻斷線	宽带断线	寬頻斷咗線	Broadband down
VPN 斷線	VPN 断线	VPN 斷咗線	VPN down
有新裝置連入	有新设备连入	有新裝置連入嚟	New device joined
通知	通知	通知	Notifications
推送到手機	推送到手机	推送到手機	Push to phone
在 Bark App 複製你的推送網址。	在 Bark App 复制你的推送网址。	喺 Bark App 複製你嘅推送網址。	Copy your push URL in the Bark app.
在 ntfy App 訂閱一個自己改的主題名稱，再填在這裏。名稱要難猜。	在 ntfy App 订阅一个自己起的主题名称，再填在这里。名称要难猜。	喺 ntfy App 訂閱一個自己改嘅主題名，再填喺呢度。個名要難估。	Subscribe to a topic name of your own in the ntfy app and enter it here. Make it hard to guess.
用 @BotFather 建立機械人取得 Token，並先向它發一個訊息。	用 @BotFather 建立机器人获取 Token，并先向它发一个消息。	用 @BotFather 開個機械人攞 Token，再先向佢發一個訊息。	Create a bot with @BotFather to get a token, then send your bot a message.
不在家時也收得到。	不在家时也收得到。	唔喺屋企都收得到。	Reaches you away from home too.
服務	服务	服務	Service
網址	网址	網址	Address
主題	主题	主題	Topic
記錄	记录	記錄	History
清除	清除	清除	Clear
沒有通知	没有通知	冇通知	No notifications
已關閉推送	已关闭推送	閂咗推送	Push is off
已發出一個測試通知	已发出一个测试通知	發咗一個測試通知	A test notification was sent
還原到「{}」	还原到“{}”	還原到「{}」	Restore to “{}”
刪除備份	删除备份	刪除備份	Delete the backup
還原這個備份？	还原这个备份？	還原呢個備份？	Restore this backup?
Wi-Fi、裝置、規則和端口會換成備份時的設定。	Wi-Fi、设备、规则和端口会换成备份时的设置。	Wi-Fi、裝置、規則同端口會換返備份嗰陣嘅設定。	Wi-Fi, devices, rules and ports go back to how they were in the backup.
還原	还原	還原	Restore
已還原	已还原	還原咗	Restored
已還原，{} 個端口不適用於這個網絡，已略過	已还原，{} 个端口不适用于这个网络，已略过	還原咗，{} 個端口唔啱呢個網絡，略過咗	Restored. {} ports do not fit this network and were skipped.
備份	备份	備份	Backups
備份存在這部裝置，包括 Wi-Fi、裝置、規則、端口、DDNS 和訪客 Wi-Fi。每部路由器最多保留 10 個。	备份存在这台设备，包括 Wi-Fi、设备、规则、端口、DDNS 和访客 Wi-Fi。每台路由器最多保留 10 个。	備份存喺呢部裝置，包括 Wi-Fi、裝置、規則、端口、DDNS 同訪客 Wi-Fi。每部路由器最多留 10 個。	Backups are kept on this device: Wi-Fi, devices, rules, ports, DDNS and guest Wi-Fi. Up to 10 for each router.
立即備份	立即备份	即刻備份	Back up now
已備份	已备份	備份咗	Backed up
重新連接寬頻	重新连接宽带	重新連接寬頻	Reconnect broadband
改用公共 DNS	改用公共 DNS	改用公共 DNS	Use a public DNS
重新啟動 VPN	重启 VPN	重新啟動 VPN	Restart the VPN
更新訂閱	更新订阅	更新訂閱	Update the subscription
暫時關閉 VPN	暂时关闭 VPN	暫時閂咗 VPN	Turn the VPN off for now
開啟 VPN	开启 VPN	開 VPN	Turn on the VPN
重新啟動路由器	重启路由器	重新啟動路由器	Restart the router
重新啟動路由器？	重启路由器？	重新啟動路由器？	Restart the router?
網絡會中斷約一分鐘。	网络会中断约一分钟。	網絡會斷大約一分鐘。	The network is down for about a minute.
重新啟動	重启	重新啟動	Restart
診斷網絡	诊断网络	診斷網絡	Diagnose the network
正在檢查…	正在检查…	檢查緊…	Checking…
未能完成檢查	未能完成检查	檢查唔完	The check could not finish
再檢查	再检查	再檢查	Check again
掃描路由器配對二維碼	扫描路由器配对二维码	掃描路由器配對二維碼	Scan the router's pairing QR code
只需配對一次。之後可以在 App 查看線路、切換節點和修改路由器設定。	只需配对一次。之后可以在 App 查看线路、切换节点和修改路由器设置。	淨係要配對一次。之後可以喺 App 睇線路、轉節點同改路由器設定。	Once is enough. Then see its lines, switch nodes and change its settings in the app.
路由器管理密碼	路由器管理密码	路由器管理密碼	Router admin password
登入 LuCI 用的 root 密碼	登录 LuCI 用的 root 密码	登入 LuCI 用嘅 root 密碼	The root password used for LuCI
改為掃描二維碼	改为扫描二维码	改為掃描二維碼	Scan a QR code instead
二維碼在路由器 LuCI「服務 → VPN-HUB 客戶端 → 顯示配對二維碼」。	二维码在路由器 LuCI“服务 → VPN-HUB 客户端 → 显示配对二维码”。	二維碼喺路由器 LuCI「服務 → VPN-HUB 客戶端 → 顯示配對二維碼」。	The QR code is in the router's LuCI: Services → VPN-HUB Client → Show pairing QR code.
連不上路由器（{}）。請確認已連上它的 Wi-Fi。	连不上路由器（{}）。请确认已连上它的 Wi-Fi。	連唔到路由器（{}）。請確認連咗佢嘅 Wi-Fi。	Could not reach the router ({}). Check that you are on its Wi-Fi.
更新路由器到 {}？	更新路由器到 {}？	更新路由器去 {}？	Update the router to {}?
設定和配對會保留，網絡會中斷約一分鐘。	设置和配对会保留，网络会中断约一分钟。	設定同配對會保留，網絡會斷大約一分鐘。	Settings and pairings stay. The network is down for about a minute.
路由器正在更新	路由器正在更新	路由器更新緊	The router is updating
「{}」改為{}	“{}”改为{}	「{}」改做{}	“{}” now uses {}
已更改「{}」	已更改“{}”	改咗「{}」	“{}” changed
已加入 {}	已加入 {}	加咗 {}	{} added
路由器正在重新啟動	路由器正在重启	路由器重新啟動緊	The router is restarting
取消配對？	取消配对？	取消配對？	Unpair?
這部裝置將不能再控制路由器，需要重新配對。	这台设备将不能再控制路由器，需要重新配对。	呢部裝置之後控制唔到路由器，要重新配對。	This device can no longer control the router until you pair again.
取消配對	取消配对	取消配對	Unpair
總覽	总览	總覽	Overview
一般	一般	一般	General
進階	进阶	進階	Advanced
更新後才可以在 App 設定 Wi-Fi、寬頻、端口等。	更新后才可以在 App 设置 Wi-Fi、宽带、端口等。	更新之後先可以喺 App 設定 Wi-Fi、寬頻、端口等等。	Update it to set Wi-Fi, broadband, ports and more in the app.
沒有運行	没有运行	冇運行	Not running
主機連不到	主机连不上	主機連唔到	Host unreachable
新的 Wi-Fi 設定未確認	新的 Wi-Fi 设置未确认	新嘅 Wi-Fi 設定未確認	New Wi-Fi settings not confirmed
不確認的話，路由器會自動還原。	不确认的话，路由器会自动还原。	唔確認嘅話，路由器會自動還原。	Without a confirmation the router goes back to the old ones.
已啟用	已启用	啟用咗	On
（內網）	（内网）	（內網）	 (private)
連接時間	连接时间	連接時間	Connected for
今日	今日	今日	Today
下載	下载	下載	Download
上載	上传	上載	Upload
Wi-Fi 二維碼	Wi-Fi 二维码	Wi-Fi 二維碼	Wi-Fi QR code
型號	型号	型號	Model
系統	系统	系統	System
開機時間	开机时间	開咗機幾耐	Uptime
訪客 Wi-Fi	访客 Wi-Fi	訪客 Wi-Fi	Guest Wi-Fi
未見到任何裝置	未看到任何设备	未見到任何裝置	No devices seen yet
新裝置	新设备	新裝置	New devices
新裝置會用{}	新设备会用{}	新裝置會用{}	New devices will use {}
路由器正在偵測，約 15 秒	路由器正在检测，约 15 秒	路由器偵測緊，大約 15 秒	The router is checking. About 15 seconds.
偵測	检测	偵測	Check
選擇方式	选择方式	點樣揀	Selection
在下面點選一條線路就是手動	在下面点选一条线路就是手动	喺下面撳一條線路就係手動	Tap a line below for manual
已改為智能選擇	已改为智能选择	改咗做智能揀線	Smart selection is on
已改為最低延遲	已改为最低延迟	改咗做最低延遲	Lowest delay is on
  疑似被封	  疑似被封	  懷疑被封	  may be blocked
已切換（手動模式）	已切换（手动模式）	轉咗（手動模式）	Switched (manual)
網域規則	域名规则	網域規則	Domain rules
設為直連的裝置不受規則影響。	设为直连的设备不受规则影响。	設為直連嘅裝置唔受規則影響。	Devices set to Direct are not affected.
沒有規則	没有规则	冇規則	No rules
已刪除 {}	已删除 {}	刪除咗 {}	{} deleted
定時斷網	定时断网	定時斷網	Internet schedule
離線	离线	離線	Offline
今日 {}	今日 {}	今日 {}	{} today
多跳出口	多跳出口	多跳出口	Multi Hop exit
讀取失敗	读取失败	讀取唔到	Could not load
管理員未開啟	管理员未开启	管理員未開	Not turned on by the admin
路由器版本	路由器版本	路由器版本	Router version
這個版本不支援一鍵更新。請用 SSH 再執行一次安裝指令。	这个版本不支持一键更新。请用 SSH 再运行一次安装指令。	呢個版本唔支援一撳更新。請用 SSH 再行一次安裝指令。	This version cannot update itself. Run the install command again over SSH.
正在更新，約一分鐘	正在更新，约一分钟	更新緊，大約一分鐘	Updating. About a minute.
上次更新失敗：{}	上次更新失败：{}	上次更新唔到：{}	The last update failed: {}
{}，可更新到 {}	{}，可更新到 {}	{}，可以更新到 {}	{}, {} is available
路由器網頁	路由器网页	路由器網頁	Router web page
路由器正在更新訂閱	路由器正在更新订阅	路由器更新緊訂閱	The router is updating the subscription
智能選擇偏好	智能选择偏好	智能揀線偏好	Smart selection prefers
平衡	平衡	平衡	Balanced
速度優先	速度优先	速度行先	Speed
隱蔽優先	隐蔽优先	隱蔽行先	Stealth
已更新偏好	已更新偏好	更新咗偏好	Preference updated
國內網站直連	国内网站直连	國內網站直連	Chinese sites direct
已更新，路由器正在重新連接	已更新，路由器正在重新连接	更新咗，路由器重新連接緊	Updated, the router is reconnecting
自動回報封鎖	自动上报封锁	自動回報封鎖	Report blocks
線路連續失敗時通知主機換端口	线路连续失败时通知主机换端口	線路連續失敗就通知主機換端口	Asks the host for new ports when lines keep failing
「國內網站直連」已關閉，目前等同全局	“国内网站直连”已关闭，目前等同全局	「國內網站直連」閂咗，而家等同全局	“Chinese sites direct” is off, so this is the same as Global
管理員未開啟多跳，暫時等同全局	管理员未开启多跳，暂时等同全局	管理員未開多跳，暫時等同全局	Multi Hop is not turned on by the admin, so this is the same as Global
請最少選一日	请至少选一天	請最少揀一日	Choose at least one day
開始和結束時間相同	开始和结束时间相同	開始同結束時間一樣	The start and end times are the same
{} 恢復	{} 恢复	{} 恢復	Resumes {}
恢復上網	恢复上网	恢復上網	Resume internet
暫停上網	暂停上网	暫停上網	Pause internet
30 分鐘	30 分钟	30 分鐘	30 minutes
2 小時	2 小时	2 個鐘	2 hours
直到我恢復	直到我恢复	直到我恢復	Until I resume it
沒有暫停	没有暂停	冇暫停	Not paused
開始	开始	開始	Start
結束	结束	結束	End
日	日	日	Sun
一	一	一	Mon
二	二	二	Tue
三	三	三	Wed
四	四	四	Thu
五	五	五	Fri
六	六	六	Sat
本月	本月	今個月	This month
請輸入網域（如 netflix.com）或 IP	请输入域名（如 netflix.com）或 IP	請輸入網域（例如 netflix.com）或者 IP	Enter a domain (such as netflix.com) or an IP
新增網域規則	新增域名规则	加網域規則	Add a domain rule
網域或 IP	域名或 IP	網域或者 IP	Domain or IP
包括所有子網域，例如 netflix.com 亦包括 www.netflix.com。	包括所有子域名，例如 netflix.com 亦包括 www.netflix.com。	包埋所有子網域，例如 netflix.com 亦包括 www.netflix.com。	Includes every subdomain: netflix.com also covers www.netflix.com.
請輸入 Wi-Fi 名稱	请输入 Wi-Fi 名称	請輸入 Wi-Fi 名	Enter a Wi-Fi name
密碼要 8 至 63 個英文字母、數字或符號	密码要 8 至 63 个英文字母、数字或符号	密碼要 8 至 63 個英文字母、數字或者符號	The password needs 8 to 63 letters, digits or symbols
密碼要最少 6 個英文字母、數字或符號	密码要至少 6 个英文字母、数字或符号	密碼最少要 6 個英文字母、數字或者符號	The password needs at least 6 letters, digits or symbols
正在連接	正在连接	連接緊	Connecting
連接寬頻	连接宽带	連接寬頻	Connect broadband
設定 Wi-Fi	设置 Wi-Fi	設定 Wi-Fi	Set up Wi-Fi
加入 VPN	加入 VPN	加入 VPN	Add the VPN
設定完成	设置完成	設定完成	Setup complete
已經有密碼。留空就保留現在的密碼。	已经有密码。留空就保留现在的密码。	已經有密碼。留空就保留而家嘅密碼。	There is a password already. Leave this empty to keep it.
用來登入路由器和重設設定，不是 Wi-Fi 密碼。最少 6 個字。	用来登录路由器和重设设置，不是 Wi-Fi 密码。至少 6 个字。	用嚟登入路由器同重設設定，唔係 Wi-Fi 密碼。最少 6 個字。	For signing in to the router and resetting it. Not the Wi-Fi password. At least 6 characters.
下一步	下一步	下一步	Next
略過	略过	略過	Skip
完成設定	完成设置	完成設定	Finish setup
不肯定的話選自動。寬頻商給了你用戶名和密碼，就選 PPPoE。	不肯定的话选自动。运营商给了你用户名和密码，就选 PPPoE。	唔肯定就揀自動。寬頻商俾咗用戶名同密碼你，就揀 PPPoE。	Not sure? Choose Automatic. If your provider gave you a username and password, choose PPPoE.
密碼最少 8 個字。	密码至少 8 个字。	密碼最少 8 個字。	The password needs at least 8 characters.
加密	加密	加密	Security
未有連結可以留空，之後再加。	未有链接可以留空，之后再加。	未有連結可以留空，之後再加。	No link yet? Leave it empty and add it later.
使用	使用	使用	Use
其他連結	其他链接	其他連結	Another link
裝置的上網方式	设备的上网方式	啲裝置點上網	How devices go online
之後可以逐部更改。	之后可以逐台更改。	之後可以逐部改。	You can change it for each device later.
路由器正在換上新的 Wi-Fi，約 20 秒。到系統設定連接它，再返回這裏。	路由器正在换上新的 Wi-Fi，约 20 秒。到系统设置连接它，再返回这里。	路由器換緊新嘅 Wi-Fi，大約 20 秒。去系統設定連接佢，再返嚟呢度。	The router is switching to the new Wi-Fi. About 20 seconds. Join it in the system settings, then come back here.
路由器正在套用設定，約 20 秒。	路由器正在套用设置，约 20 秒。	路由器套用緊設定，大約 20 秒。	The router is applying the settings. About 20 seconds.
不加密	不加密	唔加密	Open
已還原舊設定	已还原旧设置	還原咗舊設定	Old settings restored
重新連接 Wi-Fi	重新连接 Wi-Fi	重新連接 Wi-Fi	Rejoin the Wi-Fi
沒有裝置用新設定連回來，路由器已還原。	没有设备用新设置连回来，路由器已还原。	冇裝置用新設定連返嚟，路由器還原咗。	No device came back with the new settings, so the router restored the old ones.
連回路由器後，新設定會自動保留。	连回路由器后，新设置会自动保留。	連返路由器之後，新設定會自動保留。	Once you are back on the router, the new settings are kept.
到系統設定連接「{}」。連上後，新設定會自動保留。	到系统设置连接“{}”。连上后，新设置会自动保留。	去系統設定連接「{}」。連到之後，新設定會自動保留。	Join “{}” in the system settings. Once connected, the new settings are kept.
複製密碼	复制密码	複製密碼	Copy the password
{}:{} 後還原	{}:{} 后还原	{}:{} 後還原	Restores in {}:{}
好	好	好	OK
更改 Wi-Fi？	更改 Wi-Fi？	改 Wi-Fi？	Change Wi-Fi?
所有裝置會斷開，要用新設定重新連接。	所有设备会断开，要用新设置重新连接。	所有裝置會斷開，要用新設定重新連接。	Every device drops off and has to join again with the new settings.
Wi-Fi 已更改	Wi-Fi 已更改	改咗 Wi-Fi	Wi-Fi changed
隱藏名稱	隐藏名称	隱藏個名	Hidden network
頻道	信道	頻道	Channel
頻道闊度	频道带宽	頻道闊度	Channel width
所有頻段共用名稱	所有频段共用名称	所有頻段共用一個名	Same name on all bands
訪客上得到網，但見不到家中的裝置。更改時 Wi-Fi 會短暫中斷。	访客能上网，但见不到家中的设备。更改时 Wi-Fi 会短暂中断。	訪客上到網，但係見唔到屋企嘅裝置。改嗰陣 Wi-Fi 會斷一斷。	Guests get internet but cannot see your devices. Wi-Fi drops for a moment when you change this.
訪客 Wi-Fi 已開啟	访客 Wi-Fi 已开启	開咗訪客 Wi-Fi	Guest Wi-Fi is on
訪客 Wi-Fi 已關閉	访客 Wi-Fi 已关闭	閂咗訪客 Wi-Fi	Guest Wi-Fi is off
Wi-Fi 已關閉	Wi-Fi 已关闭	閂咗 Wi-Fi	Wi-Fi is off
掃描導入二維碼	扫描导入二维码	掃描導入二維碼	Scan an import QR code
連不上路由器，請確認已連上它的 Wi-Fi	连不上路由器，请确认已连上它的 Wi-Fi	連唔到路由器，請確認連咗佢嘅 Wi-Fi	Could not reach the router. Check that you are on its Wi-Fi.
{} 日 {} 小時	{} 天 {} 小时	{} 日 {} 個鐘	{} d {} h
{} 小時 {} 分鐘	{} 小时 {} 分钟	{} 個鐘 {} 分鐘	{} h {} min
{} 分鐘	{} 分钟	{} 分鐘	{} min
語言	语言	語言	Language
跟隨系統	跟随系统	跟隨系統	Follow the system
線路選擇	线路选择	揀線方式	Line selection
優先使用難以識別的 VLESS-Reality 和 Hysteria2，只有明顯更快時才改用其他協議。	优先使用难以识别的 VLESS-Reality 和 Hysteria2，只有明显更快时才改用其他协议。	優先用難識別嘅 VLESS-Reality 同 Hysteria2，明顯快過先會改用其他協議。	Prefers VLESS-Reality and Hysteria2, which are hard to detect. Others are used only when clearly faster.
主要按延遲和穩定度挑選；適合網絡環境寬鬆的地方。	主要按延迟和稳定度挑选；适合网络环境宽松的地方。	主要按延遲同穩定度揀；啱網絡環境寬鬆嘅地方。	Goes by delay and stability. For places with few restrictions.
盡量避開特徵明顯的 WireGuard 和 OpenVPN；適合敏感時期。	尽量避开特征明显的 WireGuard 和 OpenVPN；适合敏感时期。	盡量避開特徵明顯嘅 WireGuard 同 OpenVPN；啱敏感時期。	Avoids WireGuard and OpenVPN, which are easy to spot. For sensitive times.
自動偵測並回報封鎖	自动检测并上报封锁	自動偵測同回報封鎖	Detect and report blocks
端口或協議連續兩次偵測失敗時，通知伺服器立即更換端口	端口或协议连续两次检测失败时，通知服务器立即更换端口	端口或者協議連續兩次偵測失敗，就通知伺服器即刻換端口	After two failed checks in a row, asks the server for new ports at once
中國大陸網站和 IP 不經過代理	中国大陆网站和 IP 不经过代理	中國大陸網站同 IP 唔經代理	Sites and IPs in mainland China skip the proxy
高級	高级	進階	Advanced
經主機再去其他國家；未選擇出口	经主机再去其他国家；未选择出口	經主機再去其他國家；未揀出口	On to another country through the host. No exit chosen.
這部裝置不使用	这台设备不使用	呢部裝置唔用	Off on this device
全部經 {}	全部经 {}	全部經 {}	Everything through {}
只限 {} 個網域	只限 {} 个域名	淨係 {} 個網域	Only {} domains
{} 個網域以外	{} 个域名以外	{} 個網域以外	All but {} domains
VPN-HUB 路由器	VPN-HUB 路由器	VPN-HUB 路由器	VPN-HUB routers
在 VPN-HUB 路由器的網絡自動暫停	在 VPN-HUB 路由器的网络自动暂停	喺 VPN-HUB 路由器嘅網絡自動暫停	Pause on a VPN-HUB router's network
連上已翻牆的路由器（包括其下的子路由或旁路由）時暫停本機 VPN，離開後自動恢復。自己按連接則不會暫停	连上已翻墙的路由器（包括其下的子路由或旁路由）时暂停本机 VPN，离开后自动恢复。自己点连接则不会暂停	連咗翻牆嘅路由器（包括佢下面嘅子路由或者旁路由）就暫停呢部機嘅 VPN，離開之後自動恢復。自己撳連接就唔會暫停	Pauses this device's VPN behind a router that already uses it (also through a second router) and resumes when you leave. Not if you tap Connect yourself.
連接方式	连接方式	點樣連接	How to connect
系統代理模式	系统代理模式	系統代理模式	System proxy
在 127.0.0.1:{} 提供 SOCKS5/HTTP 代理，請在系統或瀏覽器設定中填寫	在 127.0.0.1:{} 提供 SOCKS5/HTTP 代理，请在系统或浏览器设置中填写	喺 127.0.0.1:{} 提供 SOCKS5/HTTP 代理，請喺系統或者瀏覽器設定填	A SOCKS5/HTTP proxy at 127.0.0.1:{}. Enter it in the system or browser settings.
不需要管理員權限；瀏覽器和大部分應用可用	不需要管理员权限；浏览器和大部分应用可用	唔使管理員權限；瀏覽器同大部分應用用得	No administrator rights. Works for browsers and most apps.
TUN 全局模式	TUN 全局模式	TUN 全局模式	TUN (all traffic)
接管所有流量；需以系統管理員身分執行	接管所有流量；需以系统管理员身分运行	接管所有流量；要用系統管理員身分執行	Takes all traffic. Run the app as administrator.
接管所有流量；連接時會要求輸入管理員密碼	接管所有流量；连接时会要求输入管理员密码	接管所有流量；連接嗰陣會要求輸入管理員密碼	Takes all traffic. Asks for the administrator password when connecting.
本地代理（SOCKS5 / HTTP）	本地代理（SOCKS5 / HTTP）	本地代理（SOCKS5 / HTTP）	Local proxy (SOCKS5 / HTTP)
你的位置	你的位置	你嘅位置	Your location
世界地圖	世界地图	世界地圖	World map
線路：{}，網絡：{}	线路：{}，网络：{}	線路：{}，網絡：{}	Line: {}, network: {}
拉動以顯示更多	拖动以显示更多	拉郁嚟睇多啲	Drag to see more
未選擇出口	未选择出口	未揀出口	No exit chosen
揀一個國家，流量會先到主機，再由主機轉去那裏	选一个国家，流量会先到主机，再由主机转去那里	揀一個國家，流量會先去主機，再由主機轉去嗰度	Choose a country. Traffic goes to the host first, then on to there.
出口由管理員的 NordVPN、Surfshark 或 WireGuard 帳戶提供，你不用自己設定。同一個用戶的所有裝置共用一個出口。	出口由管理员的 NordVPN、Surfshark 或 WireGuard 账户提供，你不用自己设置。同一个用户的所有设备共用一个出口。	出口由管理員嘅 NordVPN、Surfshark 或者 WireGuard 帳戶提供，你唔使自己設定。同一個用戶嘅所有裝置共用一個出口。	Exits come from your admin's NordVPN, Surfshark or WireGuard account. There is nothing for you to set up. All devices of a user share one exit.
經出口的流量	经出口的流量	經出口嘅流量	Traffic through the exit
移除 {}	移除 {}	移除 {}	Remove {}
包括子網域：加入 netflix.com 也會包括 www.netflix.com。	包括子域名：加入 netflix.com 也会包括 www.netflix.com。	包埋子網域：加入 netflix.com 亦會包括 www.netflix.com。	Includes subdomains: netflix.com also covers www.netflix.com.
未能連接出口：{}	未能连接出口：{}	連唔到出口：{}	Could not reach the exit: {}
只有以下網域經主機再去出口國家，其他流量照常只經主機。	只有以下域名经主机再去出口国家，其他流量照常只经主机。	淨係以下網域經主機再去出口國家，其他流量照常淨係經主機。	Only these domains go on to the exit country. Everything else stops at the host as usual.
以下網域照常只經主機，其他流量都經出口國家。	以下域名照常只经主机，其他流量都经出口国家。	以下網域照常淨係經主機，其他流量都經出口國家。	These domains stop at the host as usual. Everything else goes on to the exit country.
這部裝置不經出口，其他裝置不受影響。	这台设备不经出口，其他设备不受影响。	呢部裝置唔經出口，其他裝置唔受影響。	This device does not use the exit. Others are not affected.
這部裝置的所有流量都先到主機，再去出口國家。	这台设备的所有流量都先到主机，再去出口国家。	呢部裝置嘅所有流量都先去主機，再去出口國家。	All traffic of this device goes to the host, then to the exit country.
管理員未有加入出口。請管理員在管理面板的「多跳」連接 NordVPN、Surfshark 或上載 WireGuard 檔案。	管理员未有加入出口。请管理员在管理面板的“多跳”连接 NordVPN、Surfshark 或上传 WireGuard 文件。	管理員未加出口。請管理員喺管理面板嘅「多跳」連接 NordVPN、Surfshark 或者上載 WireGuard 檔案。	Your admin has added no exits. Ask them to connect NordVPN or Surfshark, or upload a WireGuard file, under Multi Hop in the panel.
選擇出口國家	选择出口国家	揀出口國家	Choose the exit country
{} 個地點	{} 个地点	{} 個地點	{} locations
收起{}的城市	收起{}的城市	收埋{}嘅城市	Hide the cities of {}
顯示{}的城市	显示{}的城市	顯示{}嘅城市	Show the cities of {}
未能取得出口：{}	未能获取出口：{}	攞唔到出口：{}	Could not load the exits: {}
未能開始設定	未能开始设置	開始唔到設定	Setup could not start
導入失敗	导入失败	導入唔到	Import failed
已換多跳出口	已换多跳出口	換咗多跳出口	Multi Hop exit changed
未能設定出口	未能设置出口	設定唔到出口	Could not set the exit
把 iPhone 頂部貼近管理員的手機或 NFC 貼紙	把 iPhone 顶部贴近管理员的手机或 NFC 贴纸	將 iPhone 頂部貼近管理員部手機或者 NFC 貼紙	Hold the top of your iPhone to the admin's phone or an NFC sticker
把 NFC 貼紙貼近 iPhone 頂部	把 NFC 贴纸贴近 iPhone 顶部	將 NFC 貼紙貼近 iPhone 頂部	Hold the NFC sticker to the top of your iPhone
這部裝置不支援 NFC	这台设备不支持 NFC	呢部裝置唔支援 NFC	This device has no NFC
已取消	已取消	取消咗	Cancelled
同時找到多個 NFC，請只貼近一個	同时找到多个 NFC，请只贴近一个	同時搵到幾個 NFC，請淨係貼近一個	More than one NFC tag was found. Hold only one near.
讀取失敗，請再貼近一次（{}）	读取失败，请再贴近一次（{}）	讀唔到，請再貼近一次（{}）	Could not read it. Hold it near again ({}).
這不是 VPN-HUB 的 NFC	这不是 VPN-HUB 的 NFC	呢個唔係 VPN-HUB 嘅 NFC	This is not a VPN-HUB tag
讀取失敗，請再貼近一次	读取失败，请再贴近一次	讀唔到，請再貼近一次	Could not read it. Hold it near again.
已讀取	已读取	讀咗	Read
這張 NFC 貼紙已鎖定，不能寫入	这张 NFC 贴纸已锁定，不能写入	呢張 NFC 貼紙鎖咗，寫唔到	This NFC sticker is locked and cannot be written
這張 NFC 不支援寫入	这张 NFC 不支持写入	呢張 NFC 唔支援寫入	This NFC tag cannot be written
連結不正確	链接不正确	條連結唔啱	This link is not valid
這張 NFC 貼紙容量太小（{} bytes），請用 NTAG215 或更大的貼紙	这张 NFC 贴纸容量太小（{} bytes），请用 NTAG215 或更大的贴纸	呢張 NFC 貼紙容量太細（{} bytes），請用 NTAG215 或者更大嘅貼紙	This NFC sticker is too small ({} bytes). Use an NTAG215 or larger.
寫入失敗，請再貼近一次（{}）	写入失败，请再贴近一次（{}）	寫唔到，請再貼近一次（{}）	Could not write it. Hold it near again ({}).
已寫入	已写入	寫咗入去	Written
已連接 	已连接 	連接咗 	Connected 
先導入管理員給你的二維碼或 vpnhub:// 鏈接	先导入管理员给你的二维码或 vpnhub:// 链接	先導入管理員俾你嘅二維碼或者 vpnhub:// 連結	First import the QR code or the vpnhub:// link from your admin
由最難被識別的線路開始用，連不上才逐條試其他線路。	从最难被识别的线路开始用，连不上才逐条试其他线路。	由最難俾人認出嘅線路開始用，連唔到先逐條試其他線路。	Starts on the line that is hardest to spot, and tries the others one by one only when it stops answering. 
{} 條線路	{} 条线路	{} 條線路	{} lines
連接中切換主機會自動重新連接。	连接中切换主机会自动重新连接。	連緊嗰陣換主機會自動重新連接。	Changing the host while connected reconnects by itself.
已加入管理	已加入管理	加入咗管理	Added to Manage
這個網域沒有可用的通行密鑰，暫時只需要密碼。請新增一個。	这个域名没有可用的通行密钥，暂时只需要密码。请新增一个。	呢個網域冇可用嘅通行密鑰，暫時淨係要密碼。請加一個。	No passkey works on this domain, so the password alone is enough for now. Add one.
開啟後，在面板或 App 登入時，輸入密碼後要用通行密鑰確認（Face ID、Touch ID 或螢幕鎖）。這部裝置確認一次之後不用再登入。	开启后，在面板或 App 登录时，输入密码后要用通行密钥确认（Face ID、Touch ID 或屏幕锁）。这台设备确认一次之后不用再登录。	開咗之後，喺面板或者 App 登入，入完密碼要用通行密鑰確認（Face ID、Touch ID 或者螢幕鎖）。呢部裝置確認一次之後唔使再登入。	When on, signing in to the panel or the app also needs a passkey (Face ID, Touch ID or screen lock) after the password. This device needs it only once.
刪除{}	删除{}	刪除{}	Delete {}
再試一次	再试一次	再試一次	Try once more
其他已登入的瀏覽器和 App 會被登出，要用密碼加通行密鑰再登入。這部裝置會保持登入。	其他已登录的浏览器和 App 会被退出登录，要用密码加通行密钥再登录。这台设备会保持登录。	其他登入咗嘅瀏覽器同 App 會登出，要用密碼加通行密鑰再登入。呢部裝置會保持登入。	Other browsers and apps are signed out and need the password and a passkey. This device stays signed in.
伺服器沒有回應	服务器没有回应	伺服器冇回應	The server did not answer
未有訂閱	未有订阅	未有訂閱	No subscriptions
貼上 vpnhub:// 鏈接	粘贴 vpnhub:// 链接	貼上 vpnhub:// 連結	Paste a vpnhub:// link
vpnhub://import?… 或 https://…/s/…	vpnhub://import?… 或 https://…/s/…	vpnhub://import?… 或 https://…/s/…	vpnhub://import?… or https://…/s/…
貼上管理員給你的鏈接。	粘贴管理员给你的链接。	貼上管理員俾你嘅連結。	Paste the link from your admin.
需要重新掃描二維碼或貼上鏈接才能再用。	需要重新扫描二维码或粘贴链接才能再用。	之後要重新掃描二維碼或者貼上連結先可以再用。	To use it again you need to scan the QR code or paste the link again.
掃描訂閱二維碼	扫描订阅二维码	掃描訂閱二維碼	Scan a subscription QR code
{} 條線路 · 更新於{}	{} 条线路 · 更新于{}	{} 條線路 · 更新時間 {}	{} lines · Updated {}
伺服器證書已鎖定	服务器证书已锁定	伺服器證書鎖定咗	Server certificate pinned
更新失敗	更新失败	更新唔到	Update failed
NFC 讀取失敗：{}	NFC 读取失败：{}	NFC 讀唔到：{}	NFC could not be read: {}
結束 VPN-HUB	结束 VPN-HUB	結束 VPN-HUB	Quit VPN-HUB
更多	更多	更多	More
只需配對一次	只需配对一次	淨係要配對一次	Once is enough
登入 LuCI 用的 root 密碼。配對後可以在 App 查看線路、切換節點和修改路由器設定。	登录 LuCI 用的 root 密码。配对后可以在 App 查看线路、切换节点和修改路由器设置。	登入 LuCI 用嘅 root 密碼。配對之後可以喺 App 睇線路、轉節點同改路由器設定。	The root password used for LuCI. Once paired, see its lines, switch nodes and change its settings in the app.
頁面	页面	頁面	Page
保留	保留	保留	Keep
路由器已更改出口，正在重新載入設定	路由器已更改出口，正在重新载入设置	路由器改咗出口，重新載入緊設定	The router's exit changed. It is reloading its settings.
  今日 {}	  今日 {}	  今日 {}	  Today {}
正在檢查更新…	正在检查更新…	檢查緊更新…	Checking for updates…
網域或 IP，例如 netflix.com	域名或 IP，例如 netflix.com	網域或者 IP，例如 netflix.com	Domain or IP, such as netflix.com
經多跳出口	经多跳出口	經多跳出口	Through the Multi Hop exit
請輸入網域（例如 netflix.com）或 IP	请输入域名（例如 netflix.com）或 IP	請輸入網域（例如 netflix.com）或者 IP	Enter a domain (such as netflix.com) or an IP
{} 後還原	{} 后还原	{} 後還原	Restores in {}
上一步	上一步	上一步	Back
未允許使用相機	未允许使用相机	未容許用相機	Camera access is off
請到「設定 → VPN-HUB」開啟相機，或改為貼上鏈接。	请到“设置 → VPN-HUB”开启相机，或改为粘贴链接。	請去「設定 → VPN-HUB」開相機，或者改為貼上連結。	Turn on the camera in Settings → VPN-HUB, or paste the link instead.
打開設定	打开设置	打開設定	Open Settings
把二維碼放在框內	把二维码放在框内	將二維碼放喺框入面	Place the QR code inside the frame
配對失敗	配对失败	配對唔到	Pairing failed
配對「{}」（{}）	配对“{}”（{}）	配對「{}」（{}）	Pair “{}” ({})
掃描配對二維碼	扫描配对二维码	掃描配對二維碼	Scan the pairing QR code
安裝伺服器時畫面顯示的「Admin panel」網址、用戶名和密碼。App 不會保存密碼，只保存 90 日有效的登入憑證；在伺服器更改管理員密碼後要重新登入。	安装服务器时画面显示的“Admin panel”网址、用户名和密码。App 不会保存密码，只保存 90 天有效的登录凭证；在服务器更改管理员密码后要重新登录。	裝伺服器嗰陣畫面顯示嘅「Admin panel」網址、用戶名同密碼。App 唔會儲存密碼，淨係儲存 90 日有效嘅登入憑證；喺伺服器改咗管理員密碼之後要重新登入。	The “Admin panel” address, username and password shown when the server was installed. The app does not keep the password, only a sign-in that lasts 90 days. Sign in again if the admin password is changed on the server.
已登入「{}」	已登录“{}”	登入咗「{}」	Signed in to “{}”
{} 位，{} 位在線	{} 位，{} 位在线	{} 位，{} 位在線	{} users, {} online
目前速度	目前速度	而家嘅速度	Current speed
下次換端口	下次换端口	下次換端口	Next port change
{} 位用戶	{} 位用户	{} 位用戶	{} users
{}回報完全無法連接。如持續發生，請更換伺服器 IP。	{}上报完全无法连接。如持续发生，请更换服务器 IP。	{}回報完全連唔到。如果持續，請換伺服器 IP。	{} report that nothing connects. If it goes on, change the server's IP.
{}回報這個協議的所有端口都無法連接，已自動換端口。反覆出現時可暫時停用此協議。	{}上报这个协议的所有端口都无法连接，已自动换端口。反复出现时可暂时停用此协议。	{}回報呢個協議所有端口都連唔到，已經自動換端口。成日出現嘅話可以暫時停用呢個協議。	{} report that no port of this protocol works. Its ports were changed. If it keeps happening, turn this protocol off for a while.
{}回報，已換上新端口。	{}上报，已换上新端口。	{}回報，已經換咗新端口。	Reported by {}. New ports are in use.
共 {}	共 {}	一共 {}	{} in total
最後連線 {}	最后连线 {}	最後連線 {}	Last online {}
端口和協議設定	端口和协议设置	端口同協議設定	Port and protocol settings
，上次檢查 {}	，上次检查 {}	，上次檢查 {}	, checked {}
在維護時段更新（{}）	在维护时段更新（{}）	喺維護時段更新（{}）	Update in the maintenance hours ({})
深夜	深夜	深夜	at night
，將於 {} 安裝	，将于 {} 安装	，會喺 {} 安裝	, installs {}
按這個連結把 VPN 加到 VPN-HUB App	点这个链接把 VPN 加到 VPN-HUB App	撳呢條連結將 VPN 加到 VPN-HUB App	Tap this link to add the VPN to the VPN-HUB app
傳送分享連結	发送分享链接	傳送分享連結	Send the share link
分享導入鏈接（vpnhub://）	分享导入链接（vpnhub://）	分享導入連結（vpnhub://）	Share the import link (vpnhub://)
複製訂閱鏈接（Clash、Shadowrocket 等）	复制订阅链接（Clash、Shadowrocket 等）	複製訂閱連結（Clash、Shadowrocket 等等）	Copy the subscription link (Clash, Shadowrocket and others)
寫入失敗：{}	写入失败：{}	寫唔到：{}	Could not write it: {}
用戶的手機碰一碰貼紙就會打開 App 導入（未安裝會先去下載）。iPhone 不能像 Android 一樣直接用 NFC 傳送給另一部手機：Apple 只准支付、門匙和交通卡 App 這樣做。	用户的手机碰一碰贴纸就会打开 App 导入（未安装会先去下载）。iPhone 不能像 Android 一样直接用 NFC 发送给另一部手机：Apple 只准支付、门钥匙和交通卡 App 这样做。	用戶部手機掂一掂貼紙就會打開 App 導入（未裝會先去下載）。iPhone 唔可以好似 Android 咁直接用 NFC 傳去第部手機：Apple 淨係俾支付、門匙同交通卡 App 咁做。	A tap of the user's phone on the sticker opens the app and imports it (or the download page if the app is not installed). An iPhone cannot send to another phone by NFC as Android can: Apple allows that only for payment, key and transit apps.
備註：{}	备注：{}	備註：{}	Note: {}
重設後舊的二維碼和訂閱鏈接立即失效，要把新的發給這位用戶。	重设后旧的二维码和订阅链接立即失效，要把新的发给这位用户。	重設之後舊嘅二維碼同訂閱連結即刻失效，要將新嘅傳俾呢位用戶。	The old QR code and links stop working at once. Send this user the new ones.
已取消出口	已取消出口	取消咗出口	Exit removed
已更改出口	已更改出口	改咗出口	Exit changed
允許{}經另一個國家的出口上網（包括配對了這個訂閱的路由器）	允许{}经另一个国家的出口上网（包括配对了这个订阅的路由器）	容許{}經第個國家嘅出口上網（包括配對咗呢個訂閱嘅路由器）	Lets {} go online through an exit in another country (also a router that uses this subscription)
未選擇（用戶可在 App 自己揀）	未选择（用户可在 App 自己选）	未揀（用戶可以喺 App 自己揀）	Not chosen (the user can choose in the app)
新增後在用戶頁顯示二維碼，用 VPN-HUB App 掃描即可使用。	新增后在用户页显示二维码，用 VPN-HUB App 扫描即可使用。	加咗之後喺用戶頁顯示二維碼，用 VPN-HUB App 掃描就用得。	The user's page then shows a QR code to scan with the VPN-HUB app.
立即換 {} 的端口	立即换 {} 的端口	即刻換 {} 嘅端口	Change the ports of {} now
按 ⟳ 立即換那個協議的端口；舊端口保留一段時間，用戶更新訂閱後自動用新端口。	点 ⟳ 立即换那个协议的端口；旧端口保留一段时间，用户更新订阅后自动用新端口。	撳 ⟳ 即刻換嗰個協議嘅端口；舊端口會留一段時間，用戶更新訂閱之後自動用新端口。	⟳ changes the ports of that protocol now. The old ones stay open for a while, and apps move to the new ones when their subscription updates.
全部協議立即換端口	全部协议立即换端口	所有協議即刻換端口	Change the ports of every protocol now
間隔	间隔	每隔	Interval
每個協議同時開 {} 個端口	每个协议同时开 {} 个端口	每個協議同時開 {} 個端口	{} open ports for each protocol
套用端口範圍	套用端口范围	套用端口範圍	Apply the port range
自動換端口	自动换端口	自動換端口	Change ports automatically
更改即時套用。端口範圍要在伺服器防火牆和雲端安全組放行。	更改即时套用。端口范围要在服务器防火墙和云端安全组放行。	更改即時套用。端口範圍要喺伺服器防火牆同雲端安全組放行。	Changes apply at once. Allow the range in the server's firewall and the cloud provider's security group.
{} 小時	{} 小时	{} 個鐘	{} hours
更改後，網頁面板和其他已登入的裝置要用新密碼重新登入；這部裝置會自動重新登入。	更改后，网页面板和其他已登录的设备要用新密码重新登录；这台设备会自动重新登录。	改完之後，網頁面板同其他登入咗嘅裝置要用新密碼重新登入；呢部裝置會自動重新登入。	The web panel and other signed-in devices then need the new password. This device signs in again by itself.
更改密碼	更改密码	改密碼	Change the password
管理員密碼	管理员密码	管理員密碼	Admin password
出口：{}	出口：{}	出口：{}	Exit: {}
經主機再連去其他國家	经主机再连去其他国家	經主機再去其他國家	On to another country through the host
App Group {} 未設定	App Group {} 未设置	App Group {} 未設定	App Group {} is not set up
沒有設定檔，請先在 App 內匯入訂閱	没有配置文件，请先在 App 内导入订阅	冇設定檔，請先喺 App 入面導入訂閱	No configuration. Import a subscription in the app first.
核心啟動失敗：{}	核心启动失败：{}	核心啟動唔到：{}	The core could not start: {}
找不到 utun 介面	找不到 utun 接口	搵唔到 utun 介面	No utun interface was found
沒有設定檔	没有配置文件	冇設定檔	No configuration
不支援：{}	不支持：{}	唔支援：{}	Not supported: {}
需要允許加入 VPN 設定：{}	需要允许加入 VPN 配置：{}	要容許加入 VPN 設定：{}	Allow the VPN configuration to be added: {}
VPN 未連接	VPN 未连接	VPN 未連接	The VPN is not connected
沒有回應	没有回应	冇回應	No answer
打開 VPN-HUB	打开 VPN-HUB	打開 VPN-HUB	Open VPN-HUB
沒有設定檔，請先匯入訂閱	没有配置文件，请先导入订阅	冇設定檔，請先導入訂閱	No configuration. Import a subscription first.
核心啟動失敗	核心启动失败	核心啟動唔到	The core could not start
VPN 權限被拒絕	VPN 权限被拒绝	VPN 權限俾人拒絕咗	VPN permission was refused
tun2socks 啟動失敗	tun2socks 启动失败	tun2socks 啟動唔到	tun2socks could not start
此 APK 不支援本機 CPU 架構（{}）	此 APK 不支持本机 CPU 架构（{}）	呢個 APK 唔支援呢部機嘅 CPU 架構（{}）	This APK does not support this device's processor ({})
核心已退出（{}）	核心已退出（{}）	核心退出咗（{}）	The core quit ({})
在 VPN-HUB 路由器的網絡，整個網絡已經翻牆。離開後自動恢復	在 VPN-HUB 路由器的网络，整个网络已经翻墙。离开后自动恢复	喺 VPN-HUB 路由器嘅網絡，成個網絡已經翻牆。離開之後自動恢復	This VPN-HUB router covers the whole network. The VPN resumes when you leave.
VPN 已暫停	VPN 已暂停	暫停咗 VPN	VPN paused
VPN 連接	VPN 连接	VPN 連接	VPN connection
需要允許 VPN 權限才能連接	需要允许 VPN 权限才能连接	要容許 VPN 權限先連接到	Allow VPN access to connect
這部手機沒有 NFC	这部手机没有 NFC	呢部手機冇 NFC	This phone has no NFC
NFC 沒有內容	NFC 没有内容	NFC 冇內容	The NFC tag is empty
這張 NFC 貼紙容量太小（{} bytes）	这张 NFC 贴纸容量太小（{} bytes）	呢張 NFC 貼紙容量太細（{} bytes）	This NFC sticker is too small ({} bytes)
這部路由器沒有 WAN 插口	这台路由器没有 WAN 插口	呢部路由器冇 WAN 插口	This router has no WAN port
請填寫寬頻用戶名和密碼	请填写宽带用户名和密码	請填寬頻用戶名同密碼	Enter the broadband username and password
請填寫正確的 IP、子網掩碼和閘道	请填写正确的 IP、子网掩码和网关	請填啱 IP、子網掩碼同閘道	Enter a valid IP address, subnet mask and gateway
上網方式無效	上网方式无效	上網方式無效	Invalid mode
DNS 要填 IP 地址	DNS 要填 IP 地址	DNS 要填 IP 地址	DNS has to be an IP address
MTU 要在 1200 至 9000 之間	MTU 要在 1200 至 9000 之间	MTU 要喺 1200 至 9000 之間	MTU has to be between 1200 and 9000
MAC 地址無效	MAC 地址无效	MAC 地址無效	Invalid MAC address
VLAN 要在 1 至 4094 之間	VLAN 要在 1 至 4094 之间	VLAN 要喺 1 至 4094 之間	VLAN has to be between 1 and 4094
上一次更改還未確認，請稍等	上一次更改还未确认，请稍等	上一次更改仲未確認，請等等	The last change is not confirmed yet. Please wait.
設定已還原	设置已还原	設定還原咗	Settings restored
新設定未有人確認，路由器已還原舊設定	新设置未有人确认，路由器已还原旧设置	新設定冇人確認，路由器還原咗舊設定	Nobody confirmed the new settings, so the router went back to the old ones
Wi-Fi 名稱要 1 至 32 個字元（中文每個字佔 3 個）	Wi-Fi 名称要 1 至 32 个字符（中文每个字占 3 个）	Wi-Fi 名要 1 至 32 個字元（中文每個字佔 3 個）	The Wi-Fi name can have 1 to 32 characters (a Chinese character counts as 3)
Wi-Fi 名稱有不支援的字元	Wi-Fi 名称有不支持的字符	Wi-Fi 名有唔支援嘅字元	The Wi-Fi name has characters that are not supported
Wi-Fi 密碼要 8 至 63 個英文字母、數字或符號	Wi-Fi 密码要 8 至 63 个英文字母、数字或符号	Wi-Fi 密碼要 8 至 63 個英文字母、數字或者符號	The Wi-Fi password needs 8 to 63 letters, digits or symbols
找不到這個 Wi-Fi 頻段	找不到这个 Wi-Fi 频段	搵唔到呢個 Wi-Fi 頻段	This Wi-Fi band was not found
這部路由器不支援這種加密方式	这台路由器不支持这种加密方式	呢部路由器唔支援呢種加密方式	This router does not support this kind of security
頻道無效	信道无效	頻道無效	Invalid channel
頻寬無效	频宽无效	頻道闊度無效	Invalid channel width
國家代碼無效	国家代码无效	國家代碼無效	Invalid country code
這部路由器沒有 Wi-Fi	这台路由器没有 Wi-Fi	呢部路由器冇 Wi-Fi	This router has no Wi-Fi
沒有要更改的設定	没有要更改的设置	冇嘢要改	Nothing to change
路由器已還原舊設定	路由器已还原旧设置	路由器還原咗舊設定	The router went back to the old settings
新設定還在套用	新设置还在套用	新設定仲套用緊	The new settings are still being applied
Wi-Fi 還在啟動	Wi-Fi 还在启动	Wi-Fi 仲啟動緊	Wi-Fi is still starting
Wi-Fi 用新設定啟動不到，路由器已還原舊設定	Wi-Fi 用新设置启动不了，路由器已还原旧设置	Wi-Fi 用新設定啟動唔到，路由器還原咗舊設定	Wi-Fi could not start with the new settings, so the router went back to the old ones
時間無效	时间无效	時間無效	Invalid time
找不到這個服務	找不到这个服务	搵唔到呢個服務	This service was not found
設定無效	设置无效	設定無效	Invalid setting
找不到這條規則	找不到这条规则	搵唔到呢條規則	This rule was not found
類型無效	类型无效	類型無效	Invalid type
端口要在 1 至 65535 之間，或者一個範圍，例如 5000-5010	端口要在 1 至 65535 之间，或者一个范围，例如 5000-5010	端口要喺 1 至 65535 之間，或者一個範圍，例如 5000-5010	A port is between 1 and 65535, or a range such as 5000-5010
請揀 TCP 或 UDP	请选 TCP 或 UDP	請揀 TCP 或 UDP	Choose TCP or UDP
端口 {} 已經有規則「{}」	端口 {} 已经有规则“{}”	端口 {} 已經有規則「{}」	Port {} already has the rule “{}”
裝置 IP 要是 {}/{} 內的一部裝置	设备 IP 要是 {}/{} 内的一台设备	裝置 IP 要係 {}/{} 入面嘅一部裝置	The device's IP has to be inside {}/{}
內部端口無效，範圍要同外部端口一樣長	内部端口无效，范围要同外部端口一样长	內部端口無效，範圍要同外部端口一樣長	Invalid device port. The range has to be as long as the outside one.
寬頻接駁	宽带连接	寬頻接駁	Broadband link
沒有設定 WAN	没有设置 WAN	冇設定 WAN	No WAN set up
網線沒有訊號	网线没有信号	網線冇訊號	No signal on the cable
未取得地址（{}）	未获取地址（{}）	未攞到地址（{}）	No address yet ({})
寬頻線未接好	宽带线未接好	寬頻線未接好	The broadband cable is loose
路由器的 WAN 插口沒有訊號。檢查網線是否插好、寬頻機是否開著。	路由器的 WAN 插口没有信号。检查网线是否插好、光猫是否开著。	路由器嘅 WAN 插口冇訊號。睇吓條網線有冇插好、寬頻機有冇開。	The router's WAN port has no signal. Check that the cable is in and the modem is on.
寬頻登入失敗	宽带登录失败	寬頻登入唔到	Broadband sign-in failed
路由器撥號未成功。檢查寬頻用戶名和密碼，或者重新啟動寬頻機。	路由器拨号未成功。检查宽带用户名和密码，或者重启光猫。	路由器撥號唔成功。檢查寬頻用戶名同密碼，或者重新啟動寬頻機。	The router could not sign in to broadband. Check the username and password, or restart the modem.
寬頻未連接	宽带未连接	寬頻未連接	Broadband not connected
路由器向寬頻機拿不到地址。重新啟動寬頻機，等兩分鐘再試。	路由器向光猫拿不到地址。重启光猫，等两分钟再试。	路由器喺寬頻機攞唔到地址。重新啟動寬頻機，等兩分鐘再試。	The modem gave the router no address. Restart the modem, wait two minutes and try again.
寬頻機	光猫	寬頻機	Modem
互聯網	互联网	互聯網	Internet
連得到	连得上	連到	Reachable
連不到	连不上	連唔到	Not reachable
寬頻商斷網	运营商断网	寬頻商斷咗網	Your provider is down
路由器連到寬頻機，但出不到互聯網。通常是寬頻商的問題，可以重新啟動寬頻機，或者聯絡寬頻商。	路由器连到光猫，但出不了互联网。通常是运营商的问题，可以重启光猫，或者联络运营商。	路由器連到寬頻機，但係出唔到互聯網。通常係寬頻商嘅問題，可以重新啟動寬頻機，或者搵寬頻商。	The router reaches the modem but not the internet. This is usually on the provider's side. Restart the modem or call them.
域名解析（DNS）	域名解析（DNS）	域名解析（DNS）	Domain names (DNS)
沒有 DNS	没有 DNS	冇 DNS	No DNS
DNS 出問題	DNS 出问题	DNS 出咗問題	DNS problem
路由器上到網，但查不到網站地址，所以打不開網頁。可以改用公共 DNS。	路由器能上网，但查不到网站地址，所以打不开网页。可以改用公共 DNS。	路由器上到網，但係查唔到網站地址，所以打唔開網頁。可以改用公共 DNS。	The router is online but cannot look up websites, so pages do not open. A public DNS can fix this.
寬頻和 DNS 都正常。這部路由器未導入訂閱，所以未有 VPN。	宽带和 DNS 都正常。这台路由器未导入订阅，所以未有 VPN。	寬頻同 DNS 都正常。呢部路由器未導入訂閱，所以未有 VPN。	Broadband and DNS are fine. This router has no subscription yet, so there is no VPN.
寬頻和 DNS 都正常。路由器的 VPN 是關閉的。	宽带和 DNS 都正常。路由器的 VPN 是关闭的。	寬頻同 DNS 都正常。路由器嘅 VPN 係閂咗。	Broadband and DNS are fine. The router's VPN is off.
訂閱已失效	订阅已失效	訂閱失效咗	The subscription is no longer valid
用戶已停用或到期	用户已停用或到期	用戶停用咗或者過咗期	The user is disabled or expired
找不到主機的網域	找不到主机的域名	搵唔到主機嘅網域	The host's domain was not found
主機拒絕連接	主机拒绝连接	主機拒絕連接	The host refused the connection
主機沒有回應	主机没有回应	主機冇回應	The host does not answer
主機的證書不受信任	主机的证书不受信任	主機嘅證書唔受信任	The host's certificate is not trusted
主機的證書有變	主机的证书有变	主機嘅證書變咗	The host's certificate has changed
VPN 主機	VPN 主机	VPN 主機	VPN host
連不到（{}）	连不上（{}）	連唔到（{}）	Not reachable ({})
路由器的 VPN	路由器的 VPN	路由器嘅 VPN	The router's VPN
VPN 沒有運行	VPN 没有运行	VPN 冇運行	The VPN is not running
路由器的 VPN 程式停了，重新啟動就可以。	路由器的 VPN 程序停了，重启就可以。	路由器嘅 VPN 程式停咗，重新啟動就得。	The router's VPN program has stopped. Restarting it fixes this.
{} / {} 條用得	{} / {} 条可用	{} / {} 條用得	{} of {} work
請向管理員拿新的連結，再在「進階」導入。	请向管理员要新的链接，再在“进阶”导入。	請向管理員攞新嘅連結，再喺「進階」導入。	Ask your admin for a new link and import it under Advanced.
線路全部被封	线路全部被封	線路全部俾人封咗	Every line is blocked
主機開著，但每條線路都連不到，可能是端口被封。更新訂閱會請主機換端口。	主机开著，但每条线路都连不上，可能是端口被封。更新订阅会请主机换端口。	主機開緊，但係每條線路都連唔到，可能係端口俾人封咗。更新訂閱會叫主機換端口。	The host is up but no line gets through. Its ports may be blocked. Updating the subscription asks the host for new ones.
連不到 VPN 主機	连不上 VPN 主机	連唔到 VPN 主機	The VPN host cannot be reached
寬頻正常，但主機沒有回應。可能是主機關機、斷網，或者 IP 被封。可以暫時關閉 VPN 直接上網。	宽带正常，但主机没有回应。可能是主机关机、断网，或者 IP 被封。可以暂时关闭 VPN 直接上网。	寬頻正常，但係主機冇回應。可能係主機閂咗機、斷咗網，或者 IP 俾人封咗。可以暫時閂咗 VPN 直接上網。	Broadband is fine but the host does not answer. It may be off, offline, or its IP blocked. You can turn the VPN off for now and go online directly.
經 VPN 上網	经 VPN 上网	經 VPN 上網	Internet through the VPN
打不開網站	打不开网站	打唔開網站	Websites do not open
經 VPN 上不到網	经 VPN 上不了网	經 VPN 上唔到網	No internet through the VPN
線路連得到，但經它打不開網站。可以換一條線路，或者重新啟動 VPN。	线路连得上，但经它打不开网站。可以换一条线路，或者重启 VPN。	線路連到，但係經佢打唔開網站。可以換條線路，或者重新啟動 VPN。	The line connects but websites do not open through it. Try another line or restart the VPN.
一切正常	一切正常	一切正常	Everything works
寬頻、DNS、主機和線路都正常。如果只是某一部裝置有問題，可以重新連接它的 Wi-Fi。	宽带、DNS、主机和线路都正常。如果只是某一台设备有问题，可以重新连接它的 Wi-Fi。	寬頻、DNS、主機同線路都正常。如果淨係某一部裝置有問題，可以重新連接佢嘅 Wi-Fi。	Broadband, DNS, the host and the lines are fine. If only one device has trouble, reconnect its Wi-Fi.
不支援的修復	不支持的修复	唔支援呢個修復	This fix is not supported
這不是路由器備份	这不是路由器备份	呢個唔係路由器備份	This is not a router backup
不支援這個通知服務	不支持这个通知服务	唔支援呢個通知服務	This notification service is not supported
通知服務的金鑰格式不對	通知服务的密钥格式不对	通知服務嘅金鑰格式唔啱	The key for the notification service has the wrong format
請填寫 Telegram 的 Chat ID（數字）	请填写 Telegram 的 Chat ID（数字）	填返 Telegram 嘅 Chat ID（數字）	Enter the Telegram chat ID (digits)
路由器「{}」	路由器“{}”	路由器「{}」	Router “{}”
通知設定成功	通知设置成功	通知設定好	Notifications work
通知發送失敗，請檢查金鑰	通知发送失败，请检查密钥	通知發送唔到，請檢查金鑰	The notification could not be sent. Check the key.
路由器密碼要最少 6 個英文字母、數字或符號	路由器密码要至少 6 个英文字母、数字或符号	路由器密碼最少要 6 個英文字母、數字或者符號	The router's password needs at least 6 letters, digits or symbols
不在首次設定模式	不在首次设置模式	唔喺首次設定模式	Not in first-time setup
連結無效，要以 vpnhub:// 開頭	链接无效，要以 vpnhub:// 开头	連結無效，要以 vpnhub:// 開頭	Invalid link. It starts with vpnhub://
改不到路由器密碼	改不了路由器密码	改唔到路由器密碼	The router's password could not be changed
請設定路由器密碼	请设置路由器密码	請設定路由器密碼	Set a router password
首次設定完成	首次设置完成	首次設定完成	First-time setup complete
Wi-Fi「{}」已啟用	Wi-Fi“{}”已启用	Wi-Fi「{}」開咗	Wi-Fi “{}” is on
路由器可以使用	路由器可以使用	路由器用得	The router is ready
路由器連不到寬頻	路由器连不上宽带	路由器連唔到寬頻	The router has no broadband
寬頻已恢復	宽带已恢复	寬頻恢復咗	Broadband is back
斷線約 {} 分鐘	断线约 {} 分钟	斷咗大約 {} 分鐘	Down for about {} min
VPN 線路全部連不上	VPN 线路全部连不上	VPN 線路全部連唔到	No VPN line works
主機可能離線，或者 IP 被封	主机可能离线，或者 IP 被封	主機可能離線，或者 IP 俾人封咗	The host may be offline or its IP blocked
線路可以使用	线路可以使用	線路用得返	The lines work again
路由器重新啟動時，新設定還未確認，已還原舊設定	路由器重启时，新设置还未确认，已还原旧设置	路由器重新啟動嗰陣，新設定仲未確認，還原咗舊設定	The router restarted before the new settings were confirmed and went back to the old ones
香港銀行	香港银行	香港銀行	Hong Kong banks
內地銀行 / 支付寶 / 微信支付	内地银行 / 支付宝 / 微信支付	內地銀行 / 支付寶 / 微信支付	Mainland banks / Alipay / WeChat Pay
路由器處理不到這個要求	路由器处理不了这个要求	路由器處理唔到呢個要求	The router could not handle this request
無效的網域：{}	无效的域名：{}	網域唔啱：{}	Invalid domain: {}
上一次導入還未完成	上一次导入还未完成	上一次導入仲未完成	The last import is still going
下載不到這個訂閱	下载不到这个订阅	下載唔到呢個訂閱	This subscription could not be downloaded
連結無效	链接无效	連結無效	Invalid link
路由器未連上寬頻	路由器未连上宽带	路由器未連到寬頻	The router has no broadband yet
新訂閱的線路全部連不到	新订阅的线路全部连不上	新訂閱嘅線路全部連唔到	No line of the new subscription works
Cloudflare 帳戶內找不到 {} 的區域（Token 需要 Zone:Read 和 DNS:Edit 權限）	Cloudflare 账户内找不到 {} 的区域（Token 需要 Zone:Read 和 DNS:Edit 权限）	Cloudflare 帳戶入面搵唔到 {} 嘅區域（Token 要有 Zone:Read 同 DNS:Edit 權限）	No zone for {} in the Cloudflare account (the token needs Zone:Read and DNS:Edit)
DNSPod 回應無效	DNSPod 回应无效	DNSPod 回應無效	DNSPod sent an invalid answer
帳戶內沒有這個域名	账户内没有这个域名	帳戶入面冇呢個域名	This domain is not in the account
域名格式不對	域名格式不对	域名格式唔啱	This is not a valid domain
帳戶被暫停（更新太頻密）	账户被暂停（更新太频密）	帳戶俾人暫停咗（更新得太密）	The account is suspended (too many updates)
服務拒絕這個客戶端	服务拒绝这个客户端	服務拒絕呢個客戶端	The service refuses this client
服務暫時故障	服务暂时故障	服務暫時壞咗	The service has a temporary fault
DuckDNS 拒絕更新（域名或 Token 不對）	DuckDNS 拒绝更新（域名或 Token 不对）	DuckDNS 拒絕更新（域名或者 Token 唔啱）	DuckDNS refused the update (wrong domain or token)
不支援的服務 {}	不支持的服务 {}	唔支援嘅服務 {}	Unsupported service {}
IP 沒有變化	IP 没有变化	IP 冇變	The IP has not changed
{}，已還原舊訂閱	{}，已还原旧订阅	{}，還原咗舊訂閱	{}. The old subscription is back.
下載不到 {}.tar.gz	下载不到 {}.tar.gz	下載唔到 {}.tar.gz	Could not download {}.tar.gz
檔案校驗不符	文件校验不符	檔案校驗唔啱	The file's checksum does not match
解壓失敗	解压失败	解壓唔到	Could not unpack the file
安裝包不完整	安装包不完整	安裝包唔完整	The package is incomplete
安裝程式出錯	安装程序出错	安裝程式出錯	The installer failed
請填寫域名	请填写域名	請填域名	Enter a domain
請填寫 API Token	请填写 API Token	請填 API Token	Enter the API token
DNSPod 的 Token 格式是 ID,Token	DNSPod 的 Token 格式是 ID,Token	DNSPod 嘅 Token 格式係 ID,Token	A DNSPod token looks like ID,Token
請填寫用戶名和密碼	请填写用户名和密码	請填用戶名同密碼	Enter the username and password
請填寫更新伺服器、用戶名和密碼	请填写更新服务器、用户名和密码	請填更新伺服器、用戶名同密碼	Enter the update server, username and password
請填寫以 http:// 或 https:// 開頭的更新網址	请填写以 http:// 或 https:// 开头的更新网址	請填以 http:// 或者 https:// 開頭嘅更新網址	Enter an update URL that starts with http:// or https://
檔案沒有有效的 PrivateKey	文件没有有效的 PrivateKey	檔案冇有效嘅 PrivateKey	The file has no valid PrivateKey
檔案沒有有效的 [Peer] PublicKey	文件没有有效的 [Peer] PublicKey	檔案冇有效嘅 [Peer] PublicKey	The file has no valid [Peer] PublicKey
PresharedKey 無效	PresharedKey 无效	PresharedKey 無效	Invalid PresharedKey
檔案沒有有效的 Endpoint（主機:端口）	文件没有有效的 Endpoint（主机:端口）	檔案冇有效嘅 Endpoint（主機:端口）	The file has no valid Endpoint (host:port)
檔案沒有 Address	文件没有 Address	檔案冇 Address	The file has no Address
Address {} 無效	Address {} 无效	Address {} 無效	Invalid Address {}
DDNS 未啟用	DDNS 未启用	DDNS 未開	DDNS is off
找不到公網 IPv4：{}	找不到公网 IPv4：{}	搵唔到公網 IPv4：{}	No public IPv4 found: {}
找不到公網 IPv6：{}	找不到公网 IPv6：{}	搵唔到公網 IPv6：{}	No public IPv6 found: {}
找不到公網 IP	找不到公网 IP	搵唔到公網 IP	No public IP found
DDNS：請填寫{}	DDNS：请填写{}	DDNS：請填{}	DDNS: enter the {}
DDNS：更新網址要以 https:// 開頭	DDNS：更新网址要以 https:// 开头	DDNS：更新網址要以 https:// 開頭	DDNS: the update URL has to start with https://
DDNS：DNSPod 的 Token 格式是「ID,Token」	DDNS：DNSPod 的 Token 格式是“ID,Token”	DDNS：DNSPod 嘅 Token 格式係「ID,Token」	DDNS: a DNSPod token looks like “ID,Token”
更新伺服器	更新服务器	更新伺服器	Update server
DDNS：不支援的服務 {}	DDNS：不支持的服务 {}	DDNS：唔支援嘅服務 {}	DDNS: unsupported service {}
域名	域名	域名	Domain
DDNS：域名 {} 格式不對，例如 vpn.example.com	DDNS：域名 {} 格式不对，例如 vpn.example.com	DDNS：域名 {} 格式唔啱，例如 vpn.example.com	DDNS: {} is not a valid domain. Example: vpn.example.com
伺服器回應 {}：{}	服务器回应 {}：{}	伺服器回應 {}：{}	The server answered {}: {}
無法連接 {}：{}	无法连接 {}：{}	連唔到 {}：{}	Could not reach {}: {}
服務回應：{}	服务回应：{}	服務回應：{}	The service answered: {}
Cloudflare 回應 {}	Cloudflare 回应 {}	Cloudflare 回應 {}	Cloudflare answered {}
DNSPod 回應 {}	DNSPod 回应 {}	DNSPod 回應 {}	DNSPod answered {}
DNSPod：域名格式不對	DNSPod：域名格式不对	DNSPod：域名格式唔啱	DNSPod: this is not a valid domain
伺服器位置要填兩個字母的國家代碼（例如 HK、JP）或三個字母的機場代碼（例如 HKG、NRT），或留空自動偵測	服务器位置要填两个字母的国家代码（例如 HK、JP）或三个字母的机场代码（例如 HKG、NRT），或留空自动检测	伺服器位置要填兩個字母嘅國家代碼（例如 HK、JP）或者三個字母嘅機場代碼（例如 HKG、NRT），或者留空自動偵測	Enter the server's location as a two-letter country code (HK, JP) or a three-letter airport code (HKG, NRT), or leave it empty to detect it
位置查詢失敗：HTTP {}	位置查询失败：HTTP {}	查唔到位置：HTTP {}	The location lookup failed: HTTP {}
位置查詢沒有回傳國家	位置查询没有回传国家	查位置冇回傳國家	The location lookup returned no country
服務商拒絕了這個 Token，請檢查是否已過期或複製完整	服务商拒绝了这个 Token，请检查是否已过期或复制完整	服務商拒絕咗呢個 Token，請檢查有冇過期或者複製唔齊	The provider refused this token. Check that it has not expired and was copied in full.
NordVPN 沒有給出 NordLynx 金鑰，請確認訂閱仍然有效	NordVPN 没有给出 NordLynx 密钥，请确认订阅仍然有效	NordVPN 冇俾 NordLynx 金鑰，請確認訂閱仲有效	NordVPN gave no NordLynx key. Check that your subscription is still active.
NordVPN 伺服器清單是空的	NordVPN 服务器列表是空的	NordVPN 伺服器清單係空嘅	NordVPN's server list is empty
這個城市暫時沒有 NordVPN WireGuard 伺服器	这个城市暂时没有 NordVPN WireGuard 服务器	呢個城市暫時冇 NordVPN WireGuard 伺服器	NordVPN has no WireGuard server in this city right now
Surfshark 伺服器清單是空的	Surfshark 服务器列表是空的	Surfshark 伺服器清單係空嘅	Surfshark's server list is empty
未連接 NordVPN	未连接 NordVPN	未連接 NordVPN	NordVPN is not connected
Surfshark 已沒有這個地點	Surfshark 已没有这个地点	Surfshark 已經冇呢個地點	Surfshark no longer has this location
這個 WireGuard 檔案已被刪除	这个 WireGuard 文件已被删除	呢個 WireGuard 檔案刪除咗	This WireGuard file was deleted
不明的出口 {}	不明的出口 {}	唔知係咩出口 {}	Unknown exit {}
無法連接 GitHub：{}	无法连接 GitHub：{}	連唔到 GitHub：{}	Could not reach GitHub: {}
GitHub 回應 {}	GitHub 回应 {}	GitHub 回應 {}	GitHub answered {}
正在更新	正在更新	更新緊	Updating
已經是最新版本	已经是最新版本	已經係最新版本	This is already the latest version
{} 沒有 {}	{} 没有 {}	{} 冇 {}	{} has no {}
{} 沒有 SHA256SUMS，為安全起見不更新	{} 没有 SHA256SUMS，为安全起见不更新	{} 冇 SHA256SUMS，為咗安全唔更新	{} has no SHA256SUMS, so it was not installed for safety
SHA256SUMS 沒有 {}	SHA256SUMS 没有 {}	SHA256SUMS 冇 {}	SHA256SUMS does not list {}
下載檔案的 SHA256 不符，已放棄更新	下载文件的 SHA256 不符，已放弃更新	下載檔案嘅 SHA256 唔啱，放棄咗更新	The download's SHA256 does not match, so the update was dropped
下載失敗：{}	下载失败：{}	下載唔到：{}	Download failed: {}
下載檔案過大	下载文件过大	下載檔案太大	The download is too large
壓縮檔內沒有 {}	压缩档内没有 {}	壓縮檔入面冇 {}	The archive has no {}
只有 Linux 版可以自動更新	只有 Linux 版可以自动更新	淨係 Linux 版可以自動更新	Only the Linux version can update itself
沒有權限寫入 {}（請把資料目錄掛載為可寫的 volume，或執行 docker compose pull && docker compose up -d 更新）	没有权限写入 {}（请把数据目录挂载为可写的 volume，或运行 docker compose pull && docker compose up -d 更新）	冇權限寫入 {}（請將資料目錄掛載做可寫嘅 volume，或者執行 docker compose pull && docker compose up -d 更新）	No permission to write to {} (mount the data folder as a writable volume, or update with docker compose pull && docker compose up -d)
沒有權限寫入 {}	没有权限写入 {}	冇權限寫入 {}	No permission to write to {}
沒有這個出口	没有这个出口	冇呢個出口	There is no such exit
這個出口已不在清單上，請重新選擇	这个出口已不在列表上，请重新选择	呢個出口唔喺清單上面喇，請重新揀	This exit is no longer listed. Choose another.
請貼上完整的 NordVPN 存取權杖（Access token）	请粘贴完整的 NordVPN 存取令牌（Access token）	請貼上完整嘅 NordVPN 存取權杖（Access token）	Paste the whole NordVPN access token
私鑰（Private key）格式不對：應該是 44 個字元、以 = 結尾	私钥（Private key）格式不对：应该是 44 个字符、以 = 结尾	私鑰（Private key）格式唔啱：應該係 44 個字元、以 = 結尾	Invalid private key. It has 44 characters and ends with =
請為這個出口改個名字	请为这个出口起个名字	請幫呢個出口改個名	Give this exit a name
國家請填兩個字母的代碼，例如 JP	国家请填两个字母的代码，例如 JP	國家請填兩個字母嘅代碼，例如 JP	Enter the country as a two-letter code, such as JP
最多 50 個 WireGuard 出口	最多 50 个 WireGuard 出口	最多 50 個 WireGuard 出口	50 WireGuard exits at most
管理員未為你開啟多跳	管理员未为你开启多跳	管理員未幫你開多跳	Your admin has not turned on Multi Hop for you
需要網域和有效證書：在「TLS / SSL 證書」貼上或上載證書，或在 DDNS 設定網域後把面板 TLS 設為 Let's Encrypt	需要域名和有效证书：在“TLS / SSL 证书”粘贴或上传证书，或在 DDNS 设置域名后把面板 TLS 设为 Let's Encrypt	要有網域同有效證書：喺「TLS / SSL 證書」貼上或者上載證書，或者喺 DDNS 設定網域之後將面板 TLS 設為 Let's Encrypt	A domain and a valid certificate are needed. Paste or upload one under TLS / SSL certificate, or set a domain in DDNS and the panel's TLS to Let's Encrypt.
這是自簽證書，瀏覽器會警告	这是自签证书，浏览器会警告	呢張係自簽證書，瀏覽器會警告	This certificate is self-signed. Browsers will warn about it.
找不到受信任的簽發者，可能欠了中間證書：請貼上完整鏈（fullchain.pem）	找不到受信任的签发者，可能缺了中间证书：请粘贴完整链（fullchain.pem）	搵唔到受信任嘅簽發者，可能欠咗中間證書：請貼上完整鏈（fullchain.pem）	No trusted issuer was found. An intermediate certificate may be missing: paste the full chain (fullchain.pem).
簽發者（{}）不受一般裝置信任	签发者（{}）不受一般设备信任	簽發者（{}）唔受一般裝置信任	The issuer ({}) is not trusted by most devices
未有證書：請先在「TLS / SSL 證書」貼上或上載	未有证书：请先在“TLS / SSL 证书”粘贴或上传	未有證書：請先喺「TLS / SSL 證書」貼上或者上載	No certificate yet. Paste or upload one under TLS / SSL certificate first.
私鑰有密碼保護，請先解除密碼再貼上（openssl pkey -in key.pem -out plain.pem）	私钥有密码保护，请先解除密码再粘贴（openssl pkey -in key.pem -out plain.pem）	私鑰有密碼保護，請先解除密碼再貼上（openssl pkey -in key.pem -out plain.pem）	The private key has a password. Remove it first (openssl pkey -in key.pem -out plain.pem).
證書內容不完整或已損壞；如果是 .pfx / .p12，請先轉成 PEM	证书内容不完整或已损坏；如果是 .pfx / .p12，请先转成 PEM	證書內容唔完整或者壞咗；如果係 .pfx / .p12，請先轉做 PEM	The certificate is incomplete or damaged. Convert a .pfx or .p12 file to PEM first.
只可以有一條私鑰	只可以有一条私钥	淨係可以有一條私鑰	Only one private key is allowed
這是證書申請檔（CSR），不是證書；請用簽發機構發回的證書	这是证书申请档（CSR），不是证书；请用签发机构发回的证书	呢個係證書申請檔（CSR），唔係證書；請用簽發機構發返嚟嘅證書	This is a certificate request (CSR), not a certificate. Use the one the issuer sent back.
找不到證書：要有 -----BEGIN CERTIFICATE----- 開頭的內容	找不到证书：要有 -----BEGIN CERTIFICATE----- 开头的内容	搵唔到證書：要有 -----BEGIN CERTIFICATE----- 開頭嘅內容	No certificate found. It starts with -----BEGIN CERTIFICATE-----
找不到私鑰：要有 -----BEGIN PRIVATE KEY----- 開頭的內容	找不到私钥：要有 -----BEGIN PRIVATE KEY----- 开头的内容	搵唔到私鑰：要有 -----BEGIN PRIVATE KEY----- 開頭嘅內容	No private key found. It starts with -----BEGIN PRIVATE KEY-----
私鑰內容不完整或格式不支援	私钥内容不完整或格式不支持	私鑰內容唔完整或者格式唔支援	The private key is incomplete or in an unsupported format
私鑰和證書不是一對	私钥和证书不是一对	私鑰同證書唔係一對	The private key does not belong to this certificate
網域只填名稱，例如 vpn.example.com	域名只填名称，例如 vpn.example.com	網域淨係填名，例如 vpn.example.com	Enter only the domain's name, such as vpn.example.com
這張證書不包括 {}，只包括 {}	这张证书不包括 {}，只包括 {}	呢張證書唔包 {}，淨係包 {}	This certificate does not cover {}, only {}
這是通配證書（{}），請填要用的網域	这是通配证书（{}），请填要用的域名	呢張係通配證書（{}），請填要用嘅網域	This is a wildcard certificate ({}). Enter the domain to use.
證書內沒有可用的網域	证书内没有可用的域名	證書入面冇用得嘅網域	The certificate has no usable domain
查不到 {} 的 DNS 記錄。新的分享鏈接會用這個網域，請先把它指向這部伺服器。	查不到 {} 的 DNS 记录。新的分享链接会用这个域名，请先把它指向这台服务器。	查唔到 {} 嘅 DNS 記錄。新嘅分享連結會用呢個網域，請先將佢指向呢部伺服器。	{} has no DNS record. New share links use this domain, so point it to this server first.
{} 現在指向 {}，不是 {}。如果沒有用 CDN，請更改 DNS 記錄。	{} 现在指向 {}，不是 {}。如果没有用 CDN，请更改 DNS 记录。	{} 而家指向 {}，唔係 {}。如果冇用 CDN，請改 DNS 記錄。	{} points to {}, not {}. Unless you use a CDN, change the DNS record.
證書已在 {} 過期	证书已在 {} 过期	證書喺 {} 過咗期	The certificate expired on {}
證書要到 {} 才生效；如果日期不對，請檢查伺服器時間	证书要到 {} 才生效；如果日期不对，请检查服务器时间	證書要到 {} 先生效；如果日期唔啱，請檢查伺服器時間	The certificate is valid from {}. If that date looks wrong, check the server's clock.
現在沒有使用自己的證書	现在没有使用自己的证书	而家冇用緊自己嘅證書	You are not using your own certificate
設定路由器	设置路由器	設定路由器	Set up the router
這部手機有沒有 VPN-HUB App？	这部手机有没有 VPN-HUB App？	呢部手機有冇 VPN-HUB App？	Is the VPN-HUB app on this phone?
有，打開 App	有，打开 App	有，打開 App	Yes, open the app
沒有，在這裏設定	没有，在这里设置	冇，喺呢度設定	No, set up here
在 App 設定	在 App 设置	喺 App 設定	Set up in the app
App 會自動和這部路由器配對。	App 会自动和这台路由器配对。	App 會自動同呢部路由器配對。	The app pairs with this router by itself.
打開 VPN-HUB App	打开 VPN-HUB App	打開 VPN-HUB App	Open the VPN-HUB app
沒有跳到 App？	没有跳到 App？	冇跳去 App？	The app did not open?
按右上角「完成」。見到「取消」就按它，再選「不連接互聯網使用」。	点右上角“完成”。看到“取消”就点它，再选“不连接互联网使用”。	撳右上角「完成」。見到「取消」就撳佢，再揀「不連接互聯網使用」。	Tap Done at the top right. If you see Cancel, tap it and choose Use Without Internet.
保持連接這個 Wi-Fi，打開 VPN-HUB App。	保持连接这个 Wi-Fi，打开 VPN-HUB App。	保持連接呢個 Wi-Fi，打開 VPN-HUB App。	Stay on this Wi-Fi and open the VPN-HUB app.
App 會顯示「找到新路由器」，按「開始設定」。	App 会显示“找到新路由器”，点“开始设置”。	App 會顯示「搵到新路由器」，撳「開始設定」。	The app shows “New router found”. Tap “Set up”.
保持連接這個 Wi-Fi，返回主畫面。	保持连接这个 Wi-Fi，返回主画面。	保持連接呢個 Wi-Fi，返去主畫面。	Stay on this Wi-Fi and go to your home screen.
打開 VPN-HUB App。	打开 VPN-HUB App。	打開 VPN-HUB App。	Open the VPN-HUB app.
改為在這裏設定	改为在这里设置	改為喺呢度設定	Set up here instead
最常見	最常见	最多人用	Most common
寬頻商給了你用戶名和密碼	运营商给了你用户名和密码	寬頻商俾咗用戶名同密碼你	Your provider gave you a username and password
寬頻商給了你一組地址	运营商给了你一组地址	寬頻商俾咗一組地址你	Your provider gave you a set of addresses
所有裝置的上網方式，之後可以逐部更改。	所有设备的上网方式，之后可以逐台更改。	所有裝置嘅上網方式，之後可以逐部改。	How every device goes online. You can change it for each one later.
路由器正在換上新的 Wi-Fi，約 20 秒。到系統設定連接它。	路由器正在换上新的 Wi-Fi，约 20 秒。到系统设置连接它。	路由器換緊新嘅 Wi-Fi，大約 20 秒。去系統設定連接佢。	The router is switching to the new Wi-Fi. About 20 seconds. Join it in the system settings.
之後用 VPN-HUB App 管理這部路由器，或者用瀏覽器打開它的網頁。	之后用 VPN-HUB App 管理这台路由器，或者用浏览器打开它的网页。	之後用 VPN-HUB App 管理呢部路由器，或者用瀏覽器打開佢嘅網頁。	Manage this router with the VPN-HUB app, or open its web page in a browser.
名稱太長，最多 32 個英文字母或 10 個中文字	名称太长，最多 32 个英文字母或 10 个中文字	個名太長，最多 32 個英文字母或者 10 個中文字	The name is too long: 32 letters or 10 Chinese characters at most
正在儲存…	正在保存…	儲存緊…	Saving…
無法連接 Cloudflare：{}	无法连接 Cloudflare：{}	連唔到 Cloudflare：{}	Could not reach Cloudflare: {}
無法連接 DNSPod：{}	无法连接 DNSPod：{}	連唔到 DNSPod：{}	Could not reach DNSPod: {}
回應無效	回应无效	回應無效	Invalid answer
找不到 WAN 的公網 IPv4	找不到 WAN 的公网 IPv4	搵唔到 WAN 嘅公網 IPv4	No public IPv4 on the WAN
找不到 WAN 的公網 IPv6	找不到 WAN 的公网 IPv6	搵唔到 WAN 嘅公網 IPv6	No public IPv6 on the WAN
要最少開啟一個 Wi-Fi 頻段	要至少开启一个 Wi-Fi 频段	最少要開一個 Wi-Fi 頻段	Keep at least one Wi-Fi band on
開啟通行密鑰	开启通行密钥	開啟通行密鑰	Turn on passkey
主機 IP	主机 IP	主機 IP	Host IP
出口 IP	出口 IP	出口 IP	Exit IP
本機網絡 IP	本机网络 IP	本機網絡 IP	This network's IP
查詢中…	查询中…	查緊…	Looking up…
查不到	查不到	查唔到	Not found
收起	收起	收起	Close
顯示連接資料	显示连接信息	睇連線資料	Show connection details
主機和出口 IP	主机和出口 IP	主機和出口 IP	Host and exit IP
VPN 意外停止（iPhone 系統代號 {}），會自動重新連接。	VPN 意外停止（iPhone 系统代码 {}），会自动重新连接。	VPN 意外停咗（iPhone 系統代號 {}），會自動連返。	The VPN stopped unexpectedly (iPhone system code {}) and will reconnect by itself.
VPN 啟動失敗（iPhone 系統代號 {}），請再試一次。	VPN 启动失败（iPhone 系统代码 {}），请再试一次。	VPN 開唔到（iPhone 系統代號 {}），請再試一次。	The VPN could not start (iPhone system code {}). Try again.
VPN 在 {} 左右意外停止，已自動重新連接	VPN 在 {} 左右意外停止，已自动重新连接	VPN 喺 {} 左右意外停咗，已經自動連返	The VPN stopped unexpectedly around {} and reconnected by itself
核心錯誤：{}	核心错误：{}	核心錯誤：{}	Core error: {}
iPhone 系統停止了 VPN	iPhone 系统停止了 VPN	iPhone 系統停咗個 VPN	iPhone's system stopped the VPN
原因不明	原因不明	原因不明	Cause unknown
{}。{}；運行了 {} 分鐘，記憶體 {} MB（最高 {} MB）。	{}。{}；运行了 {} 分钟，内存 {} MB（最高 {} MB）。	{}。{}；行咗 {} 分鐘，記憶體 {} MB（最高 {} MB）。	{}. {}; it had run for {} minutes, with {} MB of memory (at most {} MB).
App 版本太舊，{} 會斷開，請更新	App 版本太旧，{} 会断开，请更新	App 版本太舊，{} 會斷開，請更新	This version of the app is too old and disconnects at {}. Please update
App 版本太舊，已斷開	App 版本太旧，已断开	App 版本太舊，已經斷開	Disconnected: this version of the app is too old
這個版本太舊，不能連接	这个版本太旧，不能连接	呢個版本太舊，唔可以連接	This version is too old to connect
有新版本 {}	有新版本 {}	有新版本 {}	Version {} is available
管理員要求 {} 或以上，你用的是 {}。舊版有些功能可能用不到，亦可能有已修正的安全和連線問題。	管理员要求 {} 或以上，你用的是 {}。旧版有些功能可能用不了，也可能有已修正的安全和连接问题。	管理員要求 {} 或以上，你用緊 {}。舊版有啲功能可能用唔到，亦可能有已經修正咗嘅安全同連線問題。	Your admin asks for {} or later; you have {}. Some features may not work in an old version, and it may have security and connection problems that are fixed since.
你用的是 {}。舊版有些功能可能用不到，亦可能有已修正的安全和連線問題。	你用的是 {}。旧版有些功能可能用不了，也可能有已修正的安全和连接问题。	你用緊 {}。舊版有啲功能可能用唔到，亦可能有已經修正咗嘅安全同連線問題。	You have {}. Some features may not work in an old version, and it may have security and connection problems that are fixed since.
可以用到 {}，之後要更新才能連接。	可以用到 {}，之后要更新才能连接。	可以用到 {}，之後要更新先連到。	You can use it until {}. After that, update to connect.
請向管理員索取新版本。	请向管理员索取新版本。	請問管理員攞新版本。	Ask your admin for the new version.
先連 30 分鐘去更新	先连 30 分钟去更新	先連 30 分鐘去更新	Connect for 30 minutes to update
稍後	稍后	遲啲先	Later
更新用的 30 分鐘今日已用過，明天可以再用。	更新用的 30 分钟今天已用过，明天可以再用。	更新用嘅 30 分鐘今日用咗喇，聽日可以再用。	The 30 minutes for updating are used up for today. You can use them again tomorrow.
App 最低版本要寫成 3.6.1 這樣	App 最低版本要写成 3.6.1 这样	App 最低版本要寫成 3.6.1 咁	Write the oldest app version like 3.6.1
App 最低版本 {} 還未推出，最新是 {}	App 最低版本 {} 还未推出，最新是 {}	App 最低版本 {} 仲未推出，最新係 {}	App version {} is not out yet. The newest is {}
這個 App 版本太舊，不能連接。舊版有些功能可能用不到，亦可能有已修正的安全和連線問題。請更新到 {} 或以上。 {}	这个 App 版本太旧，不能连接。旧版有些功能可能用不了，也可能有已修正的安全和连接问题。请更新到 {} 或以上。 {}	呢個 App 版本太舊，唔可以連接。舊版有啲功能可能用唔到，亦可能有已經修正咗嘅安全同連線問題。請更新到 {} 或以上。 {}	This version of the app is too old to connect. Some features may not work in an old version, and it may have security and connection problems that are fixed since. Update to {} or later. {}
你處於受限制網絡，連線可能受影響	你处于受限制网络，连接可能受影响	你處於受限制網絡，連線可能受影響	You're on a restricted network. Connections may be affected
你處於受限制網絡，此線路可能並不適用	你处于受限制网络，此线路可能并不适用	你處於受限制網絡，呢條線路可能用唔到	You're on a restricted network. This line may not work
下載中 {}%	下载中 {}%	下載緊 {}%	Downloading {}%
太多人正在下載，請稍後再試	太多人正在下载，请稍后再试	太多人下載緊，請遲啲再試	Too many downloads at once. Try again later
主機連不上 GitHub，請稍後再試	主机连不上 GitHub，请稍后再试	主機連唔到 GitHub，請遲啲再試	The host cannot reach GitHub. Try again later
GitHub 上還沒有這個版本，請稍後再試	GitHub 上还没有这个版本，请稍后再试	GitHub 上仲未有呢個版本，請遲啲再試	This version is not on GitHub yet. Try again later
版本不正確：{}	版本不正确：{}	版本唔正確：{}	Wrong version: {}
TLS 證書	TLS 证书	TLS 證書	TLS certificate
免費申請 Let's Encrypt 證書	免费申请 Let's Encrypt 证书	免費申請 Let's Encrypt 證書	Get a free one from Let's Encrypt
阿里雲	阿里云	阿里雲	Alibaba Cloud
用 DDNS 的 {} 帳戶	用 DDNS 的 {} 账户	用 DDNS 嗰個 {} 帳戶	The {} account used for DDNS
80 端口	80 端口	80 端口	Port 80
這部伺服器的版本未支援申請證書，請先更新伺服器	这台服务器的版本未支持申请证书，请先更新服务器	呢部伺服器嘅版本未支援申請證書，請先更新伺服器	This server is too old to request a certificate. Update it first.
已換上 Let's Encrypt 證書	已换上 Let's Encrypt 证书	換咗 Let's Encrypt 證書喇	Now using the Let's Encrypt certificate
換成 Let's Encrypt 證書？	换成 Let's Encrypt 证书？	換做 Let's Encrypt 證書？	Switch to a Let's Encrypt certificate?
申請成功後會取代現在的證書。用現在這張證書匯入的 App 可能要重新匯入。	申请成功后会取代现在的证书。用现在这张证书导入的 App 可能要重新导入。	申請成功之後會取代而家張證書。用而家呢張證書匯入嘅 App 可能要重新匯入。	It replaces the certificate in use. Apps imported with the current one may need to import again.
申請	申请	申請	Request
改回自簽證書？	改回自签证书？	改返做自簽證書？	Go back to the self-signed certificate?
證書會從伺服器刪除，也不再自動續期。用這張證書匯入的 App 要重新匯入，通行密鑰也會暫停使用。	证书会从服务器删除，也不再自动续期。用这张证书导入的 App 要重新导入，通行密钥也会暂停使用。	張證書會喺伺服器刪除，亦唔會再自動續期。用呢張證書匯入嘅 App 要重新匯入，通行密鑰亦會暫停使用。	The certificate is deleted from the server and no longer renewed. Apps imported with it need to import again, and passkeys stop working.
改回自簽	改回自签	改返做自簽	Go back
已改回自簽證書	已改回自签证书	改返做自簽證書喇	Back to the self-signed certificate
現在使用	现在使用	而家用緊	In use
到期前會自動續期。	到期前会自动续期。	到期之前會自動續期。	It renews by itself before it expires.
用瀏覽器開啟面板會有警告；App 用證書指紋核對，不受影響。	用浏览器打开面板会有警告；App 用证书指纹核对，不受影响。	用瀏覽器開面板會有警告；App 用證書指紋核對，唔受影響。	Browsers warn when opening the panel. Apps check the certificate's fingerprint and are not affected.
證書	证书	證書	Certificate
自己的證書	自己的证书	自己嘅證書	Your own
沒有使用 TLS	没有使用 TLS	冇用 TLS	No TLS
自簽證書	自签证书	自簽證書	Self-signed
有效期至	有效期至	有效期至	Valid until
申請免費證書（Let's Encrypt）	申请免费证书（Let's Encrypt）	申請免費證書（Let's Encrypt）	Free certificate (Let's Encrypt)
網域要直接指向這部伺服器，80 端口要能從外面連到，而且沒有被其他程式使用。續期時也一樣。	域名要直接指向这台服务器，80 端口要能从外面连到，而且没有被其他程序使用。续期时也一样。	網域要直接指去呢部伺服器，80 端口要喺出面連到，而且冇俾其他程式用緊。續期嗰陣都一樣。	The domain must point straight to this server, and port 80 must be reachable from outside and not used by another program. The same goes for renewals.
請用只有 AliyunDNSFullAccess 權限的 RAM 子用戶 AccessKey，不要用主帳戶的。	请用只有 AliyunDNSFullAccess 权限的 RAM 子用户 AccessKey，不要用主账户的。	請用淨係得 AliyunDNSFullAccess 權限嘅 RAM 子用戶 AccessKey，唔好用主帳戶嗰個。	Use the AccessKey of a RAM user that only has AliyunDNSFullAccess, not the main account's.
Token 格式是 ID,Token。不用開端口。	Token 格式是 ID,Token。不用开端口。	Token 格式係 ID,Token。唔使開端口。	The token looks like ID,Token. No open port needed.
不用開端口，網域也可以開啟 Cloudflare 的橙色雲。	不用开端口，域名也可以开启 Cloudflare 的橙色云。	唔使開端口，網域亦可以開 Cloudflare 橙色雲。	No open port needed, and the domain may stay behind Cloudflare's proxy.
驗證方法	验证方法	驗證方法	Verify with
重新申請	重新申请	重新申請	Request again
申請證書	申请证书	申請證書	Request certificate
按下即表示同意 Let's Encrypt 服務條款	按下即表示同意 Let's Encrypt 服务条款	撳落去即係同意 Let's Encrypt 服務條款	By requesting you agree to the Let's Encrypt terms
改回自簽證書	改回自签证书	改返做自簽證書	Go back to self-signed
無法連接阿里雲：{}	无法连接阿里云：{}	連唔到阿里雲：{}	Could not reach Alibaba Cloud: {}
阿里雲：AccessKey ID 不對，或者已停用	阿里云：AccessKey ID 不对，或者已停用	阿里雲：AccessKey ID 唔啱，或者已經停用	Alibaba Cloud: the AccessKey ID is wrong or disabled
阿里雲：AccessKey Secret 不對	阿里云：AccessKey Secret 不对	阿里雲：AccessKey Secret 唔啱	Alibaba Cloud: the AccessKey Secret is wrong
阿里雲：這個 AccessKey 沒有權限，請加上 AliyunDNSFullAccess	阿里云：这个 AccessKey 没有权限，请加上 AliyunDNSFullAccess	阿里雲：呢個 AccessKey 冇權限，請加返 AliyunDNSFullAccess	Alibaba Cloud: this AccessKey may not do that. Add AliyunDNSFullAccess.
阿里雲：路由器時間不準，請先校正時間	阿里云：路由器时间不准，请先校正时间	阿里雲：路由器時間唔準，請先校正時間	Alibaba Cloud: the router's clock is wrong. Set it first.
阿里雲：伺服器時間不準，請先校正時間	阿里云：服务器时间不准，请先校正时间	阿里雲：伺服器時間唔準，請先校正時間	Alibaba Cloud: the server's clock is wrong. Set it first.
阿里雲回應 {}	阿里云回应 {}	阿里雲回應 {}	Alibaba Cloud answered {}
阿里雲：{}（{}）	阿里云：{}（{}）	阿里雲：{}（{}）	Alibaba Cloud: {} ({})
阿里雲帳戶內找不到 {} 的域名	阿里云账户内找不到 {} 的域名	阿里雲帳戶入面搵唔到 {} 嘅域名	The Alibaba Cloud account has no domain for {}
請填寫 AccessKey ID 和 AccessKey Secret	请填写 AccessKey ID 和 AccessKey Secret	請填 AccessKey ID 同 AccessKey Secret	Enter the AccessKey ID and the AccessKey Secret
阿里雲回應無效	阿里云回应无效	阿里雲回應無效	Alibaba Cloud sent an invalid answer
請選擇驗證方法	请选择验证方法	請揀驗證方法	Choose how to verify the domain
DDNS 那個服務商不能做 DNS 驗證，請另外選一個	DDNS 那个服务商不能做 DNS 验证，请另外选一个	DDNS 嗰個服務商做唔到 DNS 驗證，請揀過另一個	The DDNS provider cannot do the DNS check. Choose another one.
DuckDNS 只可以驗證 duckdns.org 的網域	DuckDNS 只可以验证 duckdns.org 的域名	DuckDNS 淨係可以驗證 duckdns.org 嘅網域	DuckDNS can only verify duckdns.org names
正在申請，請等它完成	正在申请，请等它完成	申請緊，請等佢完成	A request is under way. Wait for it to finish.
正在連接 Let's Encrypt	正在连接 Let's Encrypt	連緊 Let's Encrypt	Contacting Let's Encrypt
驗證成功，正在簽發證書	验证成功，正在签发证书	驗證成功，簽發緊證書	Verified. The certificate is being issued
Let's Encrypt 不接受這個驗證方法	Let's Encrypt 不接受这个验证方法	Let's Encrypt 唔接受呢個驗證方法	Let's Encrypt does not accept this way of verifying
正在加入 DNS 驗證記錄	正在加入 DNS 验证记录	加緊 DNS 驗證記錄	Adding the DNS record
等候 DNS 記錄生效，通常要一兩分鐘	等待 DNS 记录生效，通常要一两分钟	等緊 DNS 記錄生效，通常要一兩分鐘	Waiting for the DNS record, usually a minute or two
這部伺服器的 80 端口已被其他程式使用，請改用 DNS 驗證	这台服务器的 80 端口已被其他程序使用，请改用 DNS 验证	呢部伺服器嘅 80 端口俾其他程式用緊，請改用 DNS 驗證	Another program uses port 80 on this server. Verify with DNS instead.
Let's Encrypt 正在驗證網域	Let's Encrypt 正在验证域名	Let's Encrypt 驗證緊網域	Let's Encrypt is verifying the domain
Let's Encrypt：申請次數太多，請在 {} 小時後再試	Let's Encrypt：申请次数太多，请在 {} 小时后再试	Let's Encrypt：申請得太多次，請 {} 個鐘之後再試	Let's Encrypt: too many requests. Try again in {} hours.
Let's Encrypt：申請次數太多，請遲些再試	Let's Encrypt：申请次数太多，请稍后再试	Let's Encrypt：申請得太多次，請遲啲再試	Let's Encrypt: too many requests. Try again later.
Let's Encrypt 連不到這部伺服器的 80 端口，請檢查防火牆和網域指向，或改用 DNS 驗證	Let's Encrypt 连不到这台服务器的 80 端口，请检查防火墙和域名指向，或改用 DNS 验证	Let's Encrypt 連唔到呢部伺服器嘅 80 端口，請檢查防火牆同網域指去邊，或者改用 DNS 驗證	Let's Encrypt could not reach port 80 on this server. Check the firewall and where the domain points, or verify with DNS.
Let's Encrypt 查不到這個網域的 DNS 記錄，請檢查網域是否正確	Let's Encrypt 查不到这个域名的 DNS 记录，请检查域名是否正确	Let's Encrypt 查唔到呢個網域嘅 DNS 記錄，請檢查網域有冇打錯	Let's Encrypt found no DNS records for this domain. Check the name.
Let's Encrypt 沒有及時回應，請再試一次	Let's Encrypt 没有及时回应，请再试一次	Let's Encrypt 冇及時回應，請再試一次	Let's Encrypt did not answer in time. Try again.
到 Cloudflare 建立 Token	到 Cloudflare 创建 Token	去 Cloudflare 整 Token	Create a token at Cloudflare
權限已填好，登入後確認建立，再把 Token 複製貼上。	权限已填好，登录后确认创建，再把 Token 复制粘贴。	權限已經填好，登入之後確認，再將 Token 複製貼上。	The permissions are filled in. Sign in, confirm, then copy the token and paste it here.
IP 要在 {}/{} 之內	IP 要在 {}/{} 之内	IP 要在 {}/{} 之內	The IP must be within {}/{}
這部裝置現在沒有 IP	这部设备现在没有 IP	呢部裝置而家冇 IP	This device has no IP right now
這個 IP 已經固定給另一部裝置	这个 IP 已经固定给另一部设备	呢個 IP 已經固定咗俾另一部裝置	This IP is already reserved for another device
有線	有线	有線	Cable
{} 部在線	{} 台在线	{} 部在線	{} online
已開機 {}	已开机 {}	開咗機 {}	Up {}
其他裝置	其他设备	其他裝置	Other devices
加入之後，全屋裝置就可以經 VPN 上網。	加入之后，全屋设备就可以经 VPN 上网。	加咗之後，全屋裝置就可以經 VPN 上網。	Once added, every device at home can use the VPN.
地點	地点	地點	Location
這部路由器的 VPN	这台路由器的 VPN	呢部路由器嘅 VPN	VPNs on this router
你不處於中國境內	你不处于中国境内	你唔喺中國境內	You are not in mainland China
只有自訂規則不經 VPN，其他等同全局	只有自定义规则不经 VPN，其他等同全局	得自訂規則唔經 VPN，其他等同全局	Only your own rules skip the VPN; the rest is like Global
分享連結	分享链接	分享連結	Share links
選擇地點（{}）	选择地点（{}）	揀地點（{}）	Choose a location ({})
移除「{}」？	移除“{}”？	移除「{}」？	Remove “{}”?
它正在使用。移除之後，全屋裝置會直接上網。	它正在使用。移除之后，全屋设备会直接上网。	而家用緊佢。移除之後，全屋裝置會直接上網。	It is in use. Once removed, every device goes online directly.
之後要用就要重新加入。	之后要用就要重新加入。	之後要用就要再加過。	You will have to add it again to use it.
已移除	已移除	移除咗	Removed
已改用「{}」	已改用“{}”	轉咗用「{}」	Now using “{}”
更換地點	更换地点	轉地點	Change location
每次用其中一個。新的用不到的話，路由器會還原之前那個。	每次用其中一个。新的用不了的话，路由器会还原之前那个。	每次用其中一個。新嗰個用唔到嘅話，路由器會還原之前嗰個。	One is used at a time. If a new one does not work, the router goes back to the one before.
加入之後，全屋裝置就可以經 VPN 上網。可以加多過一個，每次用其中一個。	加入之后，全屋设备就可以经 VPN 上网。可以加多个，每次用其中一个。	加咗之後，全屋裝置就可以經 VPN 上網。可以加多過一個，每次用其中一個。	Once added, every device at home can use the VPN. You can add several and use one at a time.
管理員給你的連結或二維碼	管理员给你的链接或二维码	管理員俾你嘅連結或者二維碼	The link or QR code from your admin
全部地點都可以選	全部地点都可以选	全部地點都揀得	Every location to choose from
全部城市都可以選	全部城市都可以选	全部城市都揀得	Every city to choose from
WireGuard 或 OpenVPN 檔案	WireGuard 或 OpenVPN 文件	WireGuard 或者 OpenVPN 檔案	WireGuard or OpenVPN file
任何服務商的 .conf 或 .ovpn	任何服务商的 .conf 或 .ovpn	任何服務商嘅 .conf 或者 .ovpn	A .conf or .ovpn from any provider
分享連結或訂閱網址	分享链接或订阅网址	分享連結或者訂閱網址	Share links or a subscription
請貼上私鑰	请粘贴私钥	請貼上私鑰	Paste the private key
請貼上 access token	请粘贴 access token	請貼上 access token	Paste the access token
請選擇檔案或者貼上內容	请选择文件或者粘贴内容	揀個檔案或者貼上內容	Choose a file or paste its text
這個檔案不是 WireGuard 或 OpenVPN 設定	这个文件不是 WireGuard 或 OpenVPN 配置	呢個檔案唔係 WireGuard 或者 OpenVPN 設定	This is not a WireGuard or OpenVPN file
在 Surfshark 網站的「手動設定」選 WireGuard，產生一組金鑰，把私鑰貼到這裡。	在 Surfshark 网站的“手动设置”选 WireGuard，生成一组密钥，把私钥粘贴到这里。	喺 Surfshark 網站嘅「手動設定」揀 WireGuard，整一組金鑰，將私鑰貼喺度。	On the Surfshark site, open Manual setup, choose WireGuard, generate a key pair and paste the private key here.
打開 Surfshark 網站	打开 Surfshark 网站	開 Surfshark 網站	Open the Surfshark site
在 Nord Account 的 NordVPN 選「手動設定」，產生一個 access token，貼到這裡。	在 Nord Account 的 NordVPN 选“手动设置”，生成一个 access token，粘贴到这里。	喺 Nord Account 嘅 NordVPN 揀「手動設定」，整一個 access token，貼喺度。	In Nord Account, open NordVPN, Set up manually, generate an access token and paste it here.
打開 Nord Account	打开 Nord Account	開 Nord Account	Open Nord Account
私鑰（Private key）	私钥（Private key）	私鑰（Private key）	Private key
檔案內容	文件内容	檔案內容	File contents
每行一條，也可以是一個訂閱網址	每行一条，也可以是一个订阅网址	每行一條，都可以係一個訂閱網址	One per line, or one subscription address
只會存放在這部路由器	只会存放在这台路由器	只會擺喺呢部路由器	Kept on this router only
選擇檔案	选择文件	揀檔案	Choose a file
這個 OpenVPN 檔案要用戶名和密碼	这个 OpenVPN 文件要用户名和密码	呢個 OpenVPN 檔案要用戶名同密碼	This OpenVPN file needs a username and password
可以不填	可以不填	可以唔填	Optional
連不到 VPN	连不上 VPN	連唔到 VPN	The VPN does not answer
寬頻正常，但這個 VPN 沒有回應。可以選另一個地點，或者暫時關閉 VPN 直接上網。	宽带正常，但这个 VPN 没有响应。可以选另一个地点，或者暂时关闭 VPN 直接上网。	寬頻正常，但呢個 VPN 冇回應。可以揀第個地點，或者暫時閂咗 VPN 直接上網。	The broadband works, but this VPN does not answer. Choose another location, or turn the VPN off for now.
這個檔案是 AmneziaWG，路由器只支援標準 WireGuard	这个文件是 AmneziaWG，路由器只支持标准 WireGuard	呢個檔案係 AmneziaWG，路由器只支援標準 WireGuard	This is an AmneziaWG file; the router supports standard WireGuard only
WireGuard 檔案的金鑰不完整	WireGuard 文件的密钥不完整	WireGuard 檔案嘅金鑰唔完整	A key in the WireGuard file is incomplete
WireGuard 檔案沒有 Address	WireGuard 文件没有 Address	WireGuard 檔案冇 Address	The WireGuard file has no Address
WireGuard 檔案沒有 Endpoint	WireGuard 文件没有 Endpoint	WireGuard 檔案冇 Endpoint	The WireGuard file has no Endpoint
不支援 TAP 模式的 OpenVPN	不支持 TAP 模式的 OpenVPN	唔支援 TAP 模式嘅 OpenVPN	OpenVPN in TAP mode is not supported
OpenVPN 檔案沒有伺服器地址	OpenVPN 文件没有服务器地址	OpenVPN 檔案冇伺服器地址	The OpenVPN file has no server address
OpenVPN 檔案欠缺 {} 的內容，要用內嵌證書的 .ovpn	OpenVPN 文件缺少 {} 的内容，要用内嵌证书的 .ovpn	OpenVPN 檔案欠咗 {} 嘅內容，要用內嵌證書嘅 .ovpn	The OpenVPN file lacks its {}; use an .ovpn with the certificates inside
OpenVPN 檔案沒有 CA 證書	OpenVPN 文件没有 CA 证书	OpenVPN 檔案冇 CA 證書	The OpenVPN file has no CA certificate
拿不到伺服器清單。這個網絡可能連不到服務商，可以改為導入它的 WireGuard 檔案。	拿不到服务器列表。这个网络可能连不上服务商，可以改为导入它的 WireGuard 文件。	攞唔到伺服器清單。呢個網絡可能連唔到服務商，可以改為導入佢嘅 WireGuard 檔案。	Could not get the list of servers. This network may block the provider; add one of its WireGuard files instead.
已沒有這個地點，請選另一個	已没有这个地点，请选另一个	已經冇咗呢個地點，揀第個啦	That location is gone; choose another
這個城市暫時沒有伺服器，請選另一個	这个城市暂时没有服务器，请选另一个	呢個城市暫時冇伺服器，揀第個啦	That city has no server right now; choose another
請先填寫內容	请先填写内容	填咗內容先	Fill it in first
最多可以加 20 個 VPN	最多可以加 20 个 VPN	最多可以加 20 個 VPN	You can add up to 20 VPNs
這是 VPN-HUB 的連結，請選「VPN-HUB」	这是 VPN-HUB 的链接，请选“VPN-HUB”	呢條係 VPN-HUB 嘅連結，要揀「VPN-HUB」	This is a VPN-HUB link; choose “VPN-HUB”
這不是 WireGuard 私鑰（44 個字，以 = 結尾）	这不是 WireGuard 私钥（44 个字符，以 = 结尾）	呢個唔係 WireGuard 私鑰（44 個字，以 = 結尾）	That is not a WireGuard private key (44 characters, ending in =)
這不是 NordVPN 的 Access token	这不是 NordVPN 的 Access token	呢個唔係 NordVPN 嘅 Access token	That is not a NordVPN access token
NordVPN 不接受這個 token，請檢查是否已過期或複製完整	NordVPN 不接受这个 token，请检查是否已过期或复制完整	NordVPN 唔接受呢個 token，睇吓係咪過咗期或者冇抄齊	NordVPN refused this token; check that it is complete and has not expired
NordVPN 沒有給出金鑰，請確認訂閱仍然有效	NordVPN 没有给出密钥，请确认订阅仍然有效	NordVPN 冇俾到金鑰，確認吓個訂閱仲有效	NordVPN gave no key; check that your subscription is active
連不到 NordVPN，請稍後再試	连不上 NordVPN，请稍后再试	連唔到 NordVPN，等陣再試	Cannot reach NordVPN; try again later
訂閱網址有問題（HTTP {}）	订阅网址有问题（HTTP {}）	訂閱網址有問題（HTTP {}）	The subscription address does not work (HTTP {})
連不到這個訂閱網址	连不上这个订阅网址	連唔到呢個訂閱網址	Cannot reach this subscription address
找不到可以用的線路。支援 Shadowsocks、VLESS、VMess、Trojan、Hysteria2、TUIC 和 AnyTLS。	找不到可以用的线路。支持 Shadowsocks、VLESS、VMess、Trojan、Hysteria2、TUIC 和 AnyTLS。	搵唔到用得嘅線路。支援 Shadowsocks、VLESS、VMess、Trojan、Hysteria2、TUIC 同 AnyTLS。	No usable line found. Shadowsocks, VLESS, VMess, Trojan, Hysteria2, TUIC and AnyTLS are supported.
找不到這個 VPN	找不到这个 VPN	搵唔到呢個 VPN	VPN not found
這個 VPN 沒有地點可以選	这个 VPN 没有地点可以选	呢個 VPN 冇地點揀	This VPN has no locations to choose from
請填寫名稱	请填写名称	填返個名	Enter a name
上一次更改還未完成，請稍等	上一次更改还没完成，请稍等	上次更改仲未搞掂，等陣	The last change is still under way; wait a moment
未加入 VPN-HUB	未加入 VPN-HUB	未加 VPN-HUB	VPN-HUB has not been added
不明的要求	不明的要求	不明的要求	Unknown request
這個 VPN 的設定不能使用	这个 VPN 的设置不能使用	呢個 VPN 嘅設定用唔到	This VPN's settings cannot be used
這個 VPN 連不到，請檢查金鑰、檔案或者連結	这个 VPN 连不上，请检查密钥、文件或者链接	呢個 VPN 連唔到，睇吓金鑰、檔案或者連結啱唔啱	This VPN does not connect; check the key, file or link
{}，已還原之前的 VPN	{}，已还原之前的 VPN	{}，已經還原返之前嘅 VPN	{}. Went back to the VPN before
選擇地點	选择地点	選擇地點	Choose a location
已更改	已更改	已更改	Changed
更改未完成，請稍後再看	更改未完成，请稍后再看	更改未完成，請遲啲再睇	The change did not finish. Check again later.
兩個都在運行	两个都在运行	兩個都行緊	Both are running
客戶端	客户端	客戶端	Client
其他裝置用這個地址連回這部路由器。用戶、端口和協議在管理面板設定。	其他设备用这个地址连回这台路由器。用户、端口和协议在管理面板设置。	其他裝置用呢個地址連返嚟呢部路由器。用戶、端口同協議喺管理面板設定。	Other devices connect back to this router at this address. Set users, ports and protocols in the admin panel.
地址	地址	地址	Address
管理面板	管理面板	管理面板	Admin panel
請輸入公開 IP 或域名	请输入公网 IP 或域名	請輸入公開 IP 或域名	Enter a public IP or a domain
管理密碼最少 8 個字	管理密码最少 8 个字符	管理密碼最少 8 個字	The admin password needs at least 8 characters
改做伺服器？	改成服务器？	轉做伺服器？	Make it a server?
改做客戶端？	改成客户端？	轉做客戶端？	Make it a client?
路由器自己的 VPN 會停止，全屋直接上網。訂閱和設定會保留。	路由器自己的 VPN 会停止，全屋直接上网。订阅和设置会保留。	路由器自己嘅 VPN 會停，全屋直接上網。訂閱同設定會保留。	The router's own VPN stops and the home goes online directly. The subscription and settings are kept.
伺服器會停止，連接著它的裝置會斷線。用戶和設定會保留。	服务器会停止，连接着它的设备会断线。用户和设置会保留。	伺服器會停，連緊佢嘅裝置會斷線。用戶同設定會保留。	The server stops and devices connected to it are cut off. Users and settings are kept.
這部路由器現在是伺服器	这台路由器现在是服务器	呢部路由器而家係伺服器	This router is now a server
這部路由器現在是客戶端	这台路由器现在是客户端	呢部路由器而家係客戶端	This router is now a client
這部路由器用作	这台路由器用作	呢部路由器用嚟做	Use this router as
正在更改，約半分鐘。	正在更改，约半分钟。	改緊，大約半分鐘。	Changing over. This takes about half a minute.
兩個都在運行。揀一個，另一個就會停止。	两个都在运行。选一个，另一个就会停止。	兩個都行緊。揀一個，另一個就會停。	Both are running. Pick one and the other stops.
兩個只可以用一個，設定會各自保留。	两个只能用一个，设置会各自保留。	兩個只可以用一個，設定會各自保留。	Only one runs at a time. Each keeps its settings.
家裏的裝置經 VPN 上網	家里的设备经 VPN 上网	屋企嘅裝置經 VPN 上網	Devices at home go online through a VPN
你在外面的手機和電腦連回這部路由器上網	你在外面的手机和电脑连回这台路由器上网	你喺出面嘅手機同電腦連返嚟呢部路由器上網	Your phones and computers away from home connect back to this router
路由器空間不足，沒有安裝伺服器程式	路由器空间不足，没有安装服务器程序	路由器唔夠位，冇裝到伺服器程式	Not enough space on the router, so the server program is not installed
新的伺服器	新的服务器	新嘅伺服器	New server
寬頻 IP 會變的話，先在 DDNS 設定域名。管理面板的用戶名稱是 admin。	宽带 IP 会变的话，先在 DDNS 设置域名。管理面板的用户名是 admin。	寬頻 IP 會變嘅話，先喺 DDNS 設定域名。管理面板嘅用戶名稱係 admin。	If your broadband IP changes, set a domain under DDNS first. The admin panel's username is admin.
公開 IP 或域名	公网 IP 或域名	公開 IP 或域名	Public IP or domain
管理密碼	管理密码	管理密碼	Admin password
最少 8 個字	最少 8 个字符	最少 8 個字	At least 8 characters
這部路由器現在是伺服器，要先改做客戶端	这台路由器现在是服务器，要先改成客户端	呢部路由器而家係伺服器，要先轉做客戶端	This router is a server now. Make it a client first.
上一次更改還未完成	上一次更改还未完成	上一次更改仲未搞掂	The last change has not finished yet
伺服器啟動不到	服务器启动不了	伺服器開唔到	The server did not start
所選：{}	所选：{}	揀咗：{}	Selected: {}
現在更新伺服器到 {}？	现在更新服务器到 {}？	而家更新伺服器到 {}？	Update the server to {} now?
要安裝的版本	要安装的版本	要裝嘅版本	Version to install
{}（最新）	{}（最新）	{}（最新）	{} (newest)
只可以更新到較新的版本，不可以裝回舊版。	只能更新到较新的版本，不能装回旧版。	只可以更新到新啲嘅版本，唔可以裝返舊版。	You can only move to a newer version, not back to an older one.
{} 不會自動安裝，之後的新版本才會。	{} 不会自动安装，之后的新版本才会。	{} 唔會自動裝，之後嘅新版本先會。	{} is not installed automatically; later versions are.
{} 有甚麼新東西	{} 有什么新东西	{} 有咩新嘢	What's new in {}
只可以更新到比 {} 新的版本	只能更新到比 {} 新的版本	只可以更新到新過 {} 嘅版本	You can only update to a version newer than {}
沒有 {} 這個版本	没有 {} 这个版本	冇 {} 呢個版本	There is no version {}
這部路由器的 CPU（$DISTRIB_ARCH）沒有現成的安裝包	这部路由器的 CPU（$DISTRIB_ARCH）没有现成的安装包	呢部路由器嘅 CPU（$DISTRIB_ARCH）冇現成嘅安裝包	There is no package for the CPU of this router ($DISTRIB_ARCH)
安裝不到 curl，請檢查路由器的網絡	安装不了 curl，请检查路由器的网络	安裝唔到 curl，請檢查路由器嘅網絡	Could not install curl. Check the router’s network
連不上主機	连不上主机	連唔到主機	Could not reach the host
下載不到安裝包，請稍後再試	下载不到安装包，请稍后再试	下載唔到安裝包，請遲啲再試	Could not download the package. Try again later
主機要先開啟 HTTPS	主机要先开启 HTTPS	主機要先開 HTTPS	The host needs HTTPS first
這個指令要在 OpenWrt 路由器上執行	这个指令要在 OpenWrt 路由器上执行	呢個指令要喺 OpenWrt 路由器度執行	Run this command on an OpenWrt router
下載不到校驗檔	下载不到校验文件	下載唔到校驗檔	Could not download the checksums
要指明版本	要指明版本	要指明版本	A version is needed
找不到這部主機的公網 IP，請在「公開 IP 或域名」填上再儲存	找不到这部主机的公网 IP，请在“公开 IP 或域名”填上再保存	搵唔到呢部主機嘅公網 IP，請喺「公開 IP 或域名」填返再儲存	Could not find this host’s public IP. Enter it under “Public IP or domain” and save again
路由器正在連接並測試，最多約一分鐘。	路由器正在连接并测试，最多约一分钟。	路由器連緊同測試緊，最多大約一分鐘。	The router is connecting and testing. This takes up to about a minute.
Surfshark 沒有回應這組私鑰。請在它的網站「手動設定」重新產生一組金鑰，再貼上新的私鑰；仍然不行就是這個網絡封鎖了 WireGuard	Surfshark 没有回应这组私钥。请在它的网站“手动设置”重新生成一组密钥，再粘贴新的私钥；仍然不行就是这个网络封锁了 WireGuard	Surfshark 冇回應呢組私鑰。請喺佢網站嘅「手動設定」重新整一組金鑰，再貼新嘅私鑰；仲係唔得就係呢個網絡封鎖咗 WireGuard	Surfshark did not answer this private key. Generate a new key pair under Manual setup on its website and paste the new private key. If that fails too, this network blocks WireGuard
WireGuard 伺服器沒有回應：金鑰已失效，或者這個網絡封鎖了 WireGuard	WireGuard 服务器没有回应：密钥已失效，或者这个网络封锁了 WireGuard	WireGuard 伺服器冇回應：金鑰失效咗，或者呢個網絡封鎖咗 WireGuard	The WireGuard server did not answer: the key is no longer valid, or this network blocks WireGuard
VPN 伺服器沒有回應這組金鑰。請確認貼上的是私鑰（Private key），不是公鑰（Public key）；如果是私鑰，請重新產生一組再試	VPN 服务器没有回应这组密钥。请确认粘贴的是私钥（Private key），不是公钥（Public key）；如果是私钥，请重新生成一组再试	VPN 伺服器冇回應呢組金鑰。請睇清楚貼嘅係私鑰（Private key），唔係公鑰（Public key）；如果係私鑰，請重新整一組再試	The VPN server did not answer this key. Check that you pasted the private key, not the public key; if it is the private key, generate a new pair and try again
之後隨時可以更換	之后随时可以更换	之後隨時都換得	You can change it any time
自動選擇（最近的）	自动选择（最近的）	自動揀（最近嗰個）	Automatic (nearest)
VPN 已連上，但線路太慢或者不穩定，請換一個地點再試	VPN 已连上，但线路太慢或者不稳定，请换一个地点再试	VPN 連到，但條線太慢或者唔穩定，請換個地點再試	The VPN is connected, but the line is too slow or unstable. Try another location.
VPN 伺服器有回應，但經它上不到網。請換一個地點再試；每個地點都不行，就檢查這個 VPN 的訂閱是否有效	VPN 服务器有回应，但经它上不了网。请换一个地点再试；每个地点都不行，就检查这个 VPN 的订阅是否有效	VPN 伺服器有回應，但經佢上唔到網。請換個地點再試；個個地點都唔得，就睇下呢個 VPN 嘅訂閱仲有冇效	The VPN server answers, but nothing gets through it. Try another location; if none works, check that your subscription to this VPN is still valid.
更改內網 IP？	更改内网 IP？	更改內網 IP？	Change the LAN IP?
所有裝置會斷線約半分鐘，再重新取得地址。固定 IP 和開放的端口會一齊搬。	所有设备会断线约半分钟，再重新获取地址。固定 IP 和开放的端口会一起搬。	所有裝置會斷線大約半分鐘，再重新攞地址。固定 IP 同開放咗嘅端口會一齊搬。	All devices drop off for about half a minute, then get new addresses. Fixed IPs and open ports move along.
關閉 DHCP？	关闭 DHCP？	熄咗 DHCP？	Turn off DHCP?
新連接的裝置不會再自動取得地址。除非有另一部路由器負責，否則不要關閉。	新连接的设备不会再自动获取地址。除非有另一台路由器负责，否则不要关闭。	新連入嘅裝置唔會再自動攞到地址。除非有另一部路由器負責，否則唔好熄。	New devices will no longer get an address by themselves. Leave it on unless another router does this.
內網 IP 已改為 {}	内网 IP 已改为 {}	內網 IP 改咗做 {}	LAN IP is now {}
已儲存，裝置重新連接後生效	已保存，设备重新连接后生效	儲存咗，裝置重新連接之後生效	Saved. Devices use it when they reconnect
內網	内网	內網	LAN
內網 IP	内网 IP	內網 IP	LAN IP
這是路由器網頁的地址。和寬頻機用同一個網段的話就要更改，例如 192.168.8.1。	这是路由器网页的地址。和光猫用同一个网段的话就要更改，例如 192.168.8.1。	呢個係路由器網頁嘅地址。同寬頻機用緊同一個網段嘅話就要改，例如 192.168.8.1。	The address of the router's web page. Change it if your modem uses the same network, for example to 192.168.8.1.
閘道和 DNS 留空就是用路由器。改用其他 DNS，分流會不準確。	网关和 DNS 留空就是用路由器。改用其他 DNS，分流会不准确。	閘道同 DNS 留空就係用路由器。改用其他 DNS，分流會唔準。	Leave gateway and DNS empty to use the router. With another DNS, split routing is less accurate.
自動派 IP 給裝置	自动分配 IP 给设备	自動派 IP 俾裝置	Give devices an IP
開始地址	起始地址	開始地址	First address
結束地址	结束地址	結束地址	Last address
租期	租期	租期	Lease time
7 日	7 天	7 日	7 days
這些裝置每次都拿到同一個地址。	这些设备每次都拿到同一个地址。	呢啲裝置每次都攞到同一個地址。	These devices always get the same address.
加入固定 IP	添加固定 IP	加入固定 IP	Add a fixed IP
請填寫 IP 地址	请填写 IP 地址	請填寫 IP 地址	Enter an IP address
開啟 DMZ？	开启 DMZ？	開 DMZ？	Turn on DMZ?
外面可以連到這部裝置的每一個端口。裝置自己要有防火牆。	外面可以连到这台设备的每一个端口。设备自己要有防火墙。	外面可以連到呢部裝置嘅每一個端口。裝置自己要有防火牆。	Every port of this device can be reached from the internet. It needs its own firewall.
其他所有端口都交給這部裝置。遊戲機連線有問題時可以試，用完就關閉。	其他所有端口都交给这台设备。游戏机联机有问题时可以试，用完就关闭。	其他所有端口都交俾呢部裝置。遊戲機連線有問題可以試，用完就熄。	All other ports go to this device. Try it when a console has trouble connecting, and turn it off afterwards.
遊戲機和下載軟件可以自己開放需要的端口。	游戏机和下载软件可以自己开放需要的端口。	遊戲機同下載軟件可以自己開需要嘅端口。	Consoles and download apps can open the ports they need.
正在安裝	正在安装	安裝緊	Installing
第一次開啟要下載一個小程式	第一次开启要下载一个小程序包	第一次開要下載一個細程式	The first time, a small package is downloaded
靜態路由	静态路由	靜態路由	Static routes
屋企有另一部路由器，後面還有一個網絡，就在這裏設定怎樣去。去這些網絡不會經 VPN。	家里有另一台路由器，后面还有一个网络，就在这里设置怎样去。去这些网络不会经过 VPN。	屋企有另一部路由器，後面仲有一個網絡，就喺度設定點樣去。去呢啲網絡唔會經 VPN。	For a network behind another router at home. Traffic to it does not use the VPN.
沒有靜態路由	没有静态路由	冇靜態路由	No static routes
經 {}	经 {}	經 {}	Via {}
路由表	路由表	路由表	Routing table
所有其他地址	所有其他地址	所有其他地址	Everything else
直接連接	直接连接	直接連接	Directly connected
新增路由	新增路由	新增路由	Add route
路由	路由	路由	Route
閘道是另一部路由器在這個網絡的 IP。	网关是另一台路由器在这个网络的 IP。	閘道係另一部路由器喺呢個網絡嘅 IP。	The gateway is the other router's IP on this network.
目的網絡	目标网络	目的網絡	Destination network
香港	香港	香港	Hong Kong
北京、上海	北京、上海	北京、上海	Beijing, Shanghai
台北	台北	台北	Taipei
澳門	澳门	澳門	Macau
新加坡	新加坡	新加坡	Singapore
吉隆坡	吉隆坡	吉隆坡	Kuala Lumpur
東京	东京	東京	Tokyo
首爾	首尔	首爾	Seoul
曼谷	曼谷	曼谷	Bangkok
倫敦	伦敦	倫敦	London
巴黎	巴黎	巴黎	Paris
柏林	柏林	柏林	Berlin
紐約	纽约	紐約	New York
洛杉磯	洛杉矶	洛杉磯	Los Angeles
多倫多	多伦多	多倫多	Toronto
溫哥華	温哥华	溫哥華	Vancouver
悉尼	悉尼	悉尼	Sydney
時間和定時重啟	时间和定时重启	時間同定時重啟	Time and scheduled restart
時間	时间	時間	Time
定時重啟、裝置定時斷網和用量都跟這個時間。	定时重启、设备定时断网和用量都按这个时间。	定時重啟、裝置定時斷網同用量都跟呢個時間。	Scheduled restarts, device schedules and data usage follow this clock.
路由器時間	路由器时间	路由器時間	Router time
時區	时区	時區	Time zone
自動對時	自动对时	自動對時	Set automatically
用這部裝置的時間	用这台设备的时间	用呢部裝置嘅時間	Use this device's time
時間已更新	时间已更新	更新咗時間	Time updated
每星期重新啟動一次可以清理記憶體。期間斷網約兩分鐘。	每星期重新启动一次可以清理内存。期间断网约两分钟。	每星期重新啟動一次可以清理記憶體。期間斷網大約兩分鐘。	A weekly restart clears the memory. The internet is off for about two minutes.
定時重新啟動	定时重新启动	定時重新啟動	Scheduled restart
名稱只可以用英文字母、數字和連字號。	名称只可以用英文字母、数字和连字符。	名稱淨係可以用英文字母、數字同連字號。	Letters, digits and hyphens only.
指示燈	指示灯	指示燈	Lights
系統日誌	系统日志	系統日誌	System log
已複製	已复制	複製咗	Copied
正在搬到 {}	正在搬到 {}	搬緊去 {}	Moving to {}
等這部裝置重新取得地址，約半分鐘。連回路由器後，新設定會自動保留。	等这台设备重新获取地址，约半分钟。连回路由器后，新设置会自动保留。	等呢部裝置重新攞地址，大約半分鐘。連返路由器之後，新設定會自動保留。	This device is getting a new address, about half a minute. Once it reaches the router again, the new settings are kept.
這部路由器正在做伺服器，外面的連線要到路由器本身，不可以同時用 DMZ	这台路由器正在做服务器，外面的连接要到路由器本身，不可以同时用 DMZ	呢部路由器做緊伺服器，外面嘅連線要去到路由器本身，唔可以同時用 DMZ	This router is a server, so connections from outside must reach it. DMZ cannot be used at the same time
內網 IP 要用 192.168.x.x、10.x.x.x 或者 172.16 至 172.31 開頭的地址	内网 IP 要用 192.168.x.x、10.x.x.x 或者 172.16 至 172.31 开头的地址	內網 IP 要用 192.168.x.x、10.x.x.x 或者 172.16 至 172.31 開頭嘅地址	The LAN IP must be 192.168.x.x, 10.x.x.x, or start with 172.16 to 172.31
子網掩碼無效	子网掩码无效	子網掩碼唔啱	The subnet mask is not valid
這個 IP 不可以給路由器用，試試用 1 結尾	这个 IP 不可以给路由器用，试试用 1 结尾	呢個 IP 唔可以俾路由器用，試下用 1 結尾	The router cannot use this IP. Try one that ends in 1
這個網段和「{}」（{}/{}）重疊，請用另一個	这个网段和“{}”（{}/{}）重叠，请用另一个	呢個網段同「{}」（{}/{}）重疊，請用另一個	This network overlaps with {} ({}/{}). Use another one
DHCP 地址範圍要在 {} 至 {} 之內	DHCP 地址范围要在 {} 至 {} 之内	DHCP 地址範圍要喺 {} 至 {} 之內	The DHCP range must be within {} to {}
DHCP 開始地址要小過結束地址	DHCP 起始地址要小于结束地址	DHCP 開始地址要細過結束地址	The first DHCP address must be lower than the last
租期要在 2 分鐘至 30 日之間	租期要在 2 分钟至 30 天之间	租期要喺 2 分鐘至 30 日之間	The lease time must be 2 minutes to 30 days
閘道要是內網入面的一個 IP	网关要是内网里面的一个 IP	閘道要係內網入面嘅一個 IP	The gateway must be an IP on the LAN
目的網絡要好似 10.0.5.0/24	目标网络要像 10.0.5.0/24	目的網絡要好似 10.0.5.0/24	The destination must look like 10.0.5.0/24
請填寫閘道的 IP	请填写网关的 IP	請填寫閘道嘅 IP	Enter the gateway's IP
閘道不可以是路由器自己	网关不可以是路由器自己	閘道唔可以係路由器自己	The gateway cannot be this router
閘道要是內網或者寬頻網絡入面的一部裝置	网关要是内网或者宽带网络里面的一台设备	閘道要係內網或者寬頻網絡入面嘅一部裝置	The gateway must be a device on the LAN or the internet connection's network
這個目的網絡已經有一條路由	这个目标网络已经有一条路由	呢個目的網絡已經有一條路由	There is already a route to this network
安裝未能完成，請檢查路由器能否上網	安装未能完成，请检查路由器能否上网	安裝唔到，請檢查路由器上唔上到網	Could not finish installing. Check that the router is online
下載不到 UPnP 套件，請檢查路由器能否上網，或者空間是否足夠	下载不到 UPnP 软件包，请检查路由器能否上网，或者空间是否足够	下載唔到 UPnP 套件，請檢查路由器上唔上到網，或者夠唔夠位	Could not download the UPnP package. Check that the router is online and has free space
時區無效	时区无效	時區唔啱	The time zone is not valid
路由器名稱只可以用英文字母、數字和連字號	路由器名称只可以用英文字母、数字和连字符	路由器名稱淨係可以用英文字母、數字同連字號	The router's name can only have letters, digits and hyphens
按時間表重新啟動	按时间表重新启动	按時間表重新啟動	Scheduled restart
路由器約兩分鐘後恢復	路由器约两分钟后恢复	路由器大約兩分鐘後恢復	The router is back in about two minutes
測試中	测试中	測試緊	Testing
上次連不到	上次连不上	上次連唔到	Did not connect last time
路由器的儲存空間不足，儲存不到。請先移除不需要的套件	路由器的存储空间不足，无法保存。请先移除不需要的软件包	路由器嘅儲存空間唔夠，儲存唔到。請先移除唔需要嘅套件	The router is out of storage, so this was not saved. Remove packages you do not need first
VPN 已連上，但經它查不到網址（DNS），請換一個地點再試	VPN 已连上，但通过它查不到网址（DNS），请换一个地点再试	VPN 已經連到，但經佢查唔到網址（DNS），請換過個地點再試	The VPN is connected, but names cannot be looked up through it (DNS). Try another place
"""#
