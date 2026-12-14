// Talk to the specific local player. Never send a global play/pause toggle.
ObjC.import('Foundation')
$.NSBundle.bundleWithPath('/System/Library/PrivateFrameworks/MediaRemote.framework').load

function run(argv) {
    const Request = $.NSClassFromString('MRNowPlayingRequest')
    const pid = Number(argv[0])
    const matches = path => path && Number(path.client.processIdentifier) === pid &&
        ObjC.unwrap(path.client.bundleIdentifier) === 'com.bytedance.douyin.desktop'
    const path = Request.localNowPlayingPlayerPath
    if (!matches(path)) return 'unavailable'
    const state = Number(Request.localPlaybackState)
    if (state === 2) return 'paused'
    if (state !== 1) return 'idle'
    const player = Request.alloc.initWithPlayerPath(path)
    if (!matches(Request.localNowPlayingPlayerPath)) return 'unavailable'
    // MediaRemote command 1 = pause. It cannot resume an already paused video.
    player.sendCommandOptionsQueueCompletion(1, $({}), null, null)
    for (let i=0; i<10; i++) {
        $.NSThread.sleepForTimeInterval(0.1)
        if (!matches(Request.localNowPlayingPlayerPath)) return 'sent'
        if (Number(Request.localPlaybackState) === 2) return 'done'
    }
    return 'unconfirmed'
}
