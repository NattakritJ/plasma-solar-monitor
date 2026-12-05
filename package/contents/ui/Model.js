.pragma library

function mapping(text,kind,optional){
    let input=String(text||"").trim();
    if(!input&&optional)return [];
    let entries=input.split(";").map(x=>x.trim());
    if(entries.length>12)throw Error("Too many "+kind+" sources (max 12)");
    let seen={};
    return entries.map((entry,index)=>{
        let pair=entry.split(":").map(x=>x.trim());
        if(pair.length!==2||!pair.every(x=>/^[A-Za-z0-9_ .-]{1,100}$/.test(x)))throw Error("Invalid "+kind+" mapping; use table:column");
        let key=pair.join(":").toLowerCase();
        if(seen[key])throw Error("Duplicate "+kind+" source");
        seen[key]=true;
        return {id:kind+index,table:pair[0],column:pair[1],kind:kind};
    });
}

function quoteIdent(name){return '"'+name.replace(/"/g,'""')+'"';}

function isoSql(ms){return "'"+new Date(ms).toISOString()+"'";}

function clampInterval(seconds){return Math.min(60,Math.max(1,Math.round(Number(seconds)||10)));}

function clampBarMax(watts){return Math.min(100000,Math.max(100,Math.round(Number(watts)||2250)));}

function fraction(value,maximum){return numeric(value)?Math.max(0,Math.min(1,value/clampBarMax(maximum))):0;}

function inverterName(table){
    let known={east_microinverter_power:"East",east_microinverter:"East",west_microinverter_power:"West",west_microinverter:"West",west2_microinverter_power:"West 2",west_microinverter_2:"West 2",west_microinverter_2_power:"West 2"};
    let normalized=String(table).toLowerCase().replace(/ /g,"_");
    if(Object.prototype.hasOwnProperty.call(known,normalized))return known[normalized];
    return String(table).replace(/_power$/i,"").replace(/_/g," ").replace(/\b[a-z]/g,x=>x.toUpperCase());
}

function inverterRows(sources,labels,values,times){
    let custom=String(labels||"").split(";").map(x=>x.trim());
    return sources.map((s,index)=>({
        id:s.id,
        name:custom[index]||inverterName(s.table),
        value:numeric(values[s.id])?values[s.id]:null,
        sampleTime:times[s.id]||0
    }));
}

function migrateMapping(key,value){
    let oldValues={
        productionSources:"east_microinverter_power:power;west_microinverter_power:power",
        loadSources:"235_floor_1:power;235_floor_2:power;236_floor_1:power",
        energySources:"East Microinverter:today_production_sensor;West Microinverter:today_production_sensor;West Microinverter 2:today_production_sensor"
    };
    let newValues={
        productionSources:"east_microinverter_power:power;west_microinverter_power:power;west2_microinverter_power:power",
        loadSources:"load_235_floor_1:power;load_235_floor_2:power;load_236_floor_1:power",
        energySources:"east_microinverter:today_production_sensor;west_microinverter:today_production_sensor;west_microinverter_2:today_production_sensor"
    };
    return Object.prototype.hasOwnProperty.call(oldValues,key)&&value===oldValues[key]?newValues[key]:value;
}

function requestSpec(endpoint,database,sql){
    let url=endpoint.trim().replace(/\/$/,"")+"/api/v3/query_sql";
    let getUrl=url+"?db="+encodeURIComponent(database.trim())+"&q="+encodeURIComponent(sql)+"&format=json";
    if(getUrl.length<=7000)return {method:"GET",url:getUrl,body:null};
    return {method:"POST",url:url,body:JSON.stringify({db:database.trim(),q:sql,format:"json"})};
}

function httpError(status,body,statusText,secret){
    let message=String(body||"");
    try{
        let parsed=JSON.parse(message);
        let detail=parsed.error||parsed.message||parsed.detail;
        if(typeof detail==="string")message=detail;
        else if(detail)message=JSON.stringify(detail);
    }catch(e){}
    if(!message)message=String(statusText||"");
    if(secret)message=message.split(secret).join("[redacted]");
    message=message.replace(/[\x00-\x1f\x7f]+/g," ").replace(/\s+/g," ").trim().slice(0,500);
    let prefix=status?"HTTP "+status:"Connection failed";
    return prefix+(message?": "+message:"");
}

function midnight(ms){let d=new Date(ms);d.setHours(0,0,0,0);return d.getTime();}

function buildSql(sources,mode,start,end){
    if(!sources.length)throw Error("No sources configured");
    if(mode!=="live"&&mode!=="energy")throw Error("Unsupported query mode");
    let from=mode==="live"?"now() - INTERVAL '45 seconds'":isoSql(start);
    let to=mode==="live"?"now()":isoSql(end);
    return sources.map(s=>{
        let col=quoteIdent(s.column),table=quoteIdent(s.table);
        let filter=" WHERE time >= "+from+" AND time <= "+to+" AND "+col+" IS NOT NULL";
        let select="SELECT '"+s.id+"' AS \"source\", ";
        if(mode==="energy")return select+"MAX(time) AS sample_time, MAX("+col+") AS value FROM "+table+filter;
        let selector="selector_last("+col+", time)";
        return select+selector+"['time'] AS sample_time, "+selector+"['value'] AS value FROM "+table+filter;
    }).join(" UNION ALL ");
}

function timestamp(value){
    if(typeof value!=="string")return NaN;
    let t=value.replace(" ","T").replace(/(\.\d{3})\d+/,"$1");
    if(!/(Z|[+-]\d\d:\d\d)$/i.test(t))t+="Z";
    return Date.parse(t);
}

function numeric(v){return typeof v==="number"&&isFinite(v);}

function decode(payload){
    if(Array.isArray(payload))return payload;
    if(payload&&Array.isArray(payload.results)){
        let rows=[];
        for(let result of payload.results){
            if(result.error)throw Error("Query returned an error");
            for(let series of (result.series||[])){
                if(!Array.isArray(series.columns)||!Array.isArray(series.values))throw Error("Unexpected query response");
                for(let values of series.values){
                    let row={};series.columns.forEach((col,i)=>{row[col]=values[i];});rows.push(row);
                }
            }
        }
        return rows;
    }
    throw Error("Unexpected query response");
}

function completeSum(values,sources){
    if(!sources.length)return null;
    let sum=0;
    for(let s of sources){let v=values[s.id];if(!numeric(v))return null;sum+=v;}
    return sum;
}

function liveValues(rows,groups,now,labels){
    let values={},times={};
    let known=groups.solar.concat(groups.load,groups.grid).map(s=>s.id);
    for(let row of rows){
        let time=timestamp(row.sample_time);
        if(known.indexOf(row.source)!==-1&&numeric(row.value)&&isFinite(time)&&time>=now-45000&&time<=now+10000&&(!times[row.source]||time>=times[row.source])){
            values[row.source]=row.value;
            times[row.source]=time;
        }
    }
    return {solar:completeSum(values,groups.solar),load:completeSum(values,groups.load),grid:completeSum(values,groups.grid),inverters:inverterRows(groups.solar,labels,values,times),sampleTime:Object.keys(times).length?Math.min.apply(null,Object.values(times)):0};
}

function energyValue(rows,sources,start,end){
    let values={};
    for(let row of rows){
        let t=timestamp(row.sample_time);
        if(numeric(row.value)&&row.value>=0&&t>=start&&t<=end+10000)values[row.source]=row.value;
    }
    return completeSum(values,sources);
}

function demoPoint(t,sources,labels,maxWatts){
    let d=new Date(t),h=d.getHours()+d.getMinutes()/60+d.getSeconds()/3600;
    let solarFactor=Math.max(0,Math.sin((h-6)/12*Math.PI));
    let values={},times={};
    for(let i=0;i<sources.length;i++){
        values[sources[i].id]=Math.round(clampBarMax(maxWatts)*solarFactor*(0.64+0.15*Math.sin(h*4+i*1.8)));
        times[sources[i].id]=t;
    }
    let solar=completeSum(values,sources)||0;
    let load=Math.max(0,850+340*Math.sin(h*2.8)+200*Math.cos(h*5)+solar*0.78);
    return {solar:solar,load:load,grid:load-solar,inverters:inverterRows(sources,labels,values,times),sampleTime:t};
}

function demoEnergy(now,sources,maximum){
    let sum=0,start=midnight(now);
    for(let t=start;t<now;t+=60000)sum+=demoPoint(t,sources,"",maximum).solar*Math.min(60000,now-t)/3600000000;
    return sum;
}
