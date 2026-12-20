local F={}
-- Short spoken lines. Tasks still need local validation / buttons.
function F.reply(n,text)
 local line=tostring(text or ''):lower()
 if n.lastAttack and (line:find('attack',1,true) or line:find('hit',1,true) or line:find('hurt',1,true)
   or line:find('angegriff',1,true) or line:find('geschlag',1,true) or line:find('verletzt',1,true)) then
  return 'You hit me. I remember.'
 end
 if n.lastThreat and (line:find('threat',1,true) or line:find('droh',1,true)) then
  return 'You threatened me. Do not push it.'
 end
 if line:find('hello',1,true) or line:find('hi ',1,true) or line:find('hey',1,true)
     or line:find('hallo',1,true) then
  return 'Hey.'
 end
 if line:find('thank',1,true) or line:find('danke',1,true) then return 'Sure.' end
 if line:find('follow',1,true) or line:find('wait',1,true) or line:find('bleib',1,true)
     or line:find('komm',1,true) then
  return 'Okay. Keep it short.'
 end
 if line:find('food',1,true) or line:find('bandage',1,true) or line:find('essen',1,true)
     or line:find('verband',1,true) then
  return 'Drop it near me if you mean it.'
 end
 if n.openQuestion then return 'I heard you.' end
 return 'Yeah?'
end
return F
