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

function makeRange(hours,now){return {start:hours===0?midnight(now):now-hours*3600000,end:now};}

function buildSql(sources,mode,start,end){
    if(!sources.length)throw Error("No sources configured");
    let from=mode==="live"?"now() - INTERVAL '30 seconds'":isoSql(start);
    let to=mode==="live"?"now()":isoSql(end);
    return sources.map(s=>{
        let col=quoteIdent(s.column),table=quoteIdent(s.table),filter=" WHERE time >= "+from+" AND time <= "+to+" AND "+col+" IS NOT NULL";
        let select="SELECT '"+s.id+"' AS \"source\", ";
        if(mode==="history")return select+"DATE_BIN(INTERVAL '1 minute', time) AS sample_time, AVG("+col+") AS value FROM "+table+filter+" GROUP BY DATE_BIN(INTERVAL '1 minute', time)";
        if(mode==="energy")return select+"MAX(time) AS sample_time, MAX("+col+") AS value FROM "+table+filter;
        return select+"MAX(time) AS sample_time, AVG("+col+") AS value FROM "+table+filter;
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

function liveValues(rows,groups,now){
    let values={},times={};
    for(let row of rows){
        let time=timestamp(row.sample_time);
        if(numeric(row.value)&&isFinite(time)&&time>=now-45000&&time<=now+10000){values[row.source]=row.value;times[row.source]=time;}
    }
    return {solar:completeSum(values,groups.solar),load:completeSum(values,groups.load),grid:completeSum(values,groups.grid),sampleTime:Object.keys(times).length?Math.min.apply(null,Object.values(times)):0};
}

function energyValue(rows,sources,start,end){
    let values={};
    for(let row of rows){
        let t=timestamp(row.sample_time);
        if(numeric(row.value)&&row.value>=0&&t>=start&&t<=end+10000)values[row.source]=row.value;
    }
    return completeSum(values,sources);
}

function historyValues(rows,groups,range){
    let buckets={};
    for(let row of rows){
        let t=timestamp(row.sample_time);
        if(!numeric(row.value)||!isFinite(t))continue;
        let minute=Math.floor(t/60000)*60000;
        if(minute<Math.floor(range.start/60000)*60000||minute>range.end)continue;
        if(!buckets[minute])buckets[minute]={};
        buckets[minute][row.source]=row.value;
    }
    let points=[];
    for(let t=Math.floor(range.start/60000)*60000;t<=range.end;t+=60000){
        let v=buckets[t]||{};
        points.push({time:Math.max(t,range.start),solar:completeSum(v,groups.solar),load:completeSum(v,groups.load),grid:completeSum(v,groups.grid)});
    }
    return points;
}

function demoPoint(t){
    let d=new Date(t),h=d.getHours()+d.getMinutes()/60;
    let solar=Math.max(0,Math.sin((h-6)/12*Math.PI))*5500*(0.82+0.16*Math.sin(h*9));
    let load=850+340*Math.sin(h*2.8)+200*Math.cos(h*5)+solar*0.78;
    return {time:t,solar:Math.max(0,solar),load:Math.max(0,load),grid:Math.max(0,load)-Math.max(0,solar)};
}

function demoHistory(range){
    let rows=[];
    for(let t=Math.floor(range.start/60000)*60000;t<=range.end;t+=60000)rows.push(demoPoint(Math.max(t,range.start)));
    return rows;
}
