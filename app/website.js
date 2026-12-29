'use client';
import {useEffect,useRef} from 'react';
import {mount} from '../lib/website-engine';
export default function Website({staffRoute=false}){
 const ref=useRef(null);
 useEffect(()=>mount(ref.current,staffRoute),[staffRoute]);
 return <div ref={ref} className="site-shell"><a className="skip-link" href="#app">Skip to content</a><header><nav aria-label="Main navigation"><a className="brand" href={staffRoute?"/admin":"/"}><i>✂</i><span>Click &amp; Trim<small>STYLE ON DEMAND</small></span></a><div className="navlinks" id="nav"/></nav></header><div className="demo" id="demo">Portfolio test environment</div><main id="app" tabIndex={-1}><p className="loading">Connecting to Click &amp; Trim…</p></main><footer><div className="inner"><span><b>Click &amp; Trim</b> · Style On-Demand, Anytime, Anywhere.</span><span id="foot"><a href="/admin">Barber / Admin login</a></span></div></footer><div id="toast" role="status" hidden/></div>
}
