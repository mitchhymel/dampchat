/// Script run in every page and frame of the app's webviews (link previews,
/// players, the Spotify sign-in) before the page's own code. It keeps sites
/// from reading the device's motion and orientation sensors, which no
/// preview needs: Android's webview hands them over without asking (and
/// GrapheneOS then tells the user dampchat tried to use sensors), iOS and
/// Windows may show a prompt.
///
/// Motion listeners are ignored, asking for permission answers "denied",
/// and the Generic Sensor classes are gone, as in a browser without them.
/// Screen rotation (`orientationchange`, `screen.orientation`) still works.
const blockMotionScript = '''
(function(){
  if (window.__dampNoMotion) return; window.__dampNoMotion = true;
  var blocked = ['devicemotion', 'deviceorientation', 'deviceorientationabsolute'];
  var add = EventTarget.prototype.addEventListener;
  EventTarget.prototype.addEventListener = function(type){
    if (blocked.indexOf(String(type)) >= 0) return;
    return add.apply(this, arguments);
  };
  blocked.forEach(function(type){
    try {
      Object.defineProperty(window, 'on' + type, {
        get: function(){ return null; }, set: function(){}
      });
    } catch (_) {}
  });
  ['DeviceMotionEvent', 'DeviceOrientationEvent'].forEach(function(name){
    var c = window[name];
    if (!c || !c.requestPermission) return;
    try {
      Object.defineProperty(c, 'requestPermission', {
        value: function(){ return Promise.resolve('denied'); }
      });
    } catch (_) {}
  });
  ['Sensor', 'Accelerometer', 'LinearAccelerationSensor', 'GravitySensor',
   'Gyroscope', 'Magnetometer', 'AbsoluteOrientationSensor',
   'RelativeOrientationSensor', 'OrientationSensor', 'AmbientLightSensor'
  ].forEach(function(name){ try { delete window[name]; } catch (_) {} });
})();
''';
