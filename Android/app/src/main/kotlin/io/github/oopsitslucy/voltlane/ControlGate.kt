package io.github.oopsitslucy.voltlane

/** Pure preconditions shared by both transports. No command is ever queued offline. */
object ControlGate {
    private val parkOnly=setOf("trunk","frunk","closeTrunk","garage","drive","windows","vent","scheduleFirmware",
        "chargeOpen","chargeClose","start","stop","sentry","keeper","unlock","lock","flash","horn")
    private val access=setOf("trunk","frunk","closeTrunk","windows","vent","unlock","lock","sentry")
    private val climate=seatOps.toSet()+setOf("heat","off","defrost","autoLeft","autoRight","wheel","keeper","overheat","temp","dualTemp")
    private val charging=setOf("start","stop","chargeOpen","chargeClose","limit","amps")
    private val music=setOf("play","previous","next","volume")
    private val firmware=Regex("""^[0-9]{4}(?:\.[0-9]{1,5}){1,5}$""")
    fun newer(offer:String,current:String):Boolean {
        val installed=current.substringBefore(" ")
        if(!firmware.matches(offer)||!firmware.matches(installed))return false
        val a=offer.split(".").map{it.toInt()}
        val b=installed.split(".").map{it.toInt()}
        for(i in 0 until maxOf(a.size,b.size)){
            val d=a.getOrElse(i){0}-b.getOrElse(i){0}
            if(d!=0)return d>0
        }
        return false
    }
    fun issue(c:Reading,j:Job,now:Long,radio:Boolean):Problem? {
        fun fresh(ts:Long)=ts>0 && now-ts in 0L..if(radio)16000L else 34999L
        if(!c.active || c.status!="online" || !fresh(c.verified))return Problem.STALE
        if(radio && (c.source!=Source.BLUETOOTH||!j.supportsRadio))return Problem.UNSUPPORTED
        if(!radio && c.source!=Source.CLOUD)return Problem.STALE
        if(radio){
            if(j.op in parkOnly && RadioField.MOTION !in c.localFields)return Problem.HOLD
            if(j.op in access && RadioField.DOORS !in c.localFields || j.op in climate && RadioField.CABIN !in c.localFields ||
                j.op in charging && RadioField.ENERGY !in c.localFields || j.op in music && RadioField.MEDIA !in c.localFields)return Problem.STALE
        }
        if(j.op in parkOnly && (!fresh(c.movementAt) || c.gear!="P" || c.moving || c.speed!=0.0))return Problem.HOLD
        if(j.op in access && !fresh(c.bodyAt) || j.op in climate && !fresh(c.climateAt) || j.op in charging && !fresh(c.chargeAt) ||
            j.op in music && !fresh(c.mediaAt))return Problem.STALE
        val ok=when(j.op){
            "unlock"->c.locked==true
            "lock"->c.locked==false && c.doors.size==4 && c.doors.all{it==false} && c.trunk==false && c.frunk==false
            "trunk"->c.trunk==false
            "frunk"->c.frunk==false
            "closeTrunk"->c.trunk==true
            "vent"->c.anyWindow==false
            "windows"->c.anyWindow==true
            "sentry"->c.sentry!=null && c.sentry!=(j.a!=0.0)
            "chargeOpen"->c.plugged==false && c.port==false
            "chargeClose"->c.plugged==false && c.port==true
            "start"->c.plugged==true && c.charging==false
            "stop"->c.charging==true
            "heat"->c.climate==false
            "off"->c.climate==true && (c.keeper==0 || j.cause=="keeperOff")
            "amps"->c.ampMax!=null && j.a in 1.0..c.ampMax.toDouble()
            "garage"->fresh(c.locationAt)&&c.latitude!=null&&c.longitude!=null
            "scheduleFirmware"->fresh(c.update.stamp)&&fresh(c.climateAt)&&c.keeper==0 && c.update.ready && c.update.version==j.version && newer(j.version,c.version)
            "addChargePlan","addPrecondition"->j.plan?.let{it.valid && it.hasPoint && it.charge==(j.op=="addChargePlan") && !it.local}==true
            "removeChargePlan","removePrecondition"->fresh(c.planAt) && j.plan!=null && c.plans.any{it.id==j.plan.id && it.charge==j.plan.charge && it.charge==(j.op=="removeChargePlan")}
            "play","previous","next","volume"->c.playing!=null
            "drive","flash","horn","limit","temp","dualTemp","defrost","wheel","autoLeft","autoRight","keeper","overheat",in seatOps->true
            else->return Problem.UNSUPPORTED
        }
        return if(ok)null else Problem.STALE
    }
    fun verifyPlan(live:Reading,r:Review,now:Long):Boolean{
        val p=r.job.plan?:return true
        if(p.charge !in live.planKinds || now-live.planAt !in 0L..34999L)return false
        val existing=live.plans.filter{it.charge==p.charge}
        val prior=existing.firstOrNull{it.id==p.id}
        if(r.job.op.startsWith("remove"))return prior!=null && p.matches(prior)
        if(r.originalPlan!=null)return prior!=null && r.originalPlan.matches(prior)
        return prior==null && existing.size<live.planLimits.getOrDefault(p.charge,64)
    }
    fun validReview(r:Review,vin:String,route:Route,now:Long,account:String)=
        r.mode==route && r.vin==vin && r.proof==account && now-r.created in 0..90000L && VehicleCodec.validVin(vin)
}
